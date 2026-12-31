#!/bin/bash
# Runs every test, or only the parts named after it: scripts/test.sh recordings clips
# None of them need a video adapter.
#
#   APP   the app to test  (default build/TapeBridge.app, built first if it's missing)
#   ARCH  run its programs as arm64 or x86_64  (default: whatever this Mac is; x86_64 needs Rosetta on Apple Silicon)
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${APP:-build/TapeBridge.app}"; ARCH="${ARCH:-$(uname -m)}"
case "$APP" in /*) ;; *) APP="$PWD/$APP" ;; esac
ENGINE="$APP/Contents/Helpers/usbtv-capture"
for tool in ffmpeg ffprobe python3; do command -v "$tool" >/dev/null || { echo "Install $tool first: brew install ffmpeg" >&2; exit 1; }; done
xcrun --find xctest >/dev/null 2>&1 || { echo "The tests need Xcode, not only its command line tools." >&2; exit 1; }
[ -x "$ENGINE" ] || APP="$APP" ./scripts/build.sh
LOGS=$(mktemp -d); trap 'rm -rf "$LOGS"' EXIT

structure() { python3 scripts/check-structure.py; }
engine_units() { # with checks for memory errors and undefined behaviour
    clang -std=gnu11 -Wall -Wextra -Werror -g -fsanitize=address,undefined -IEngine/src \
        Engine/tests/engine_tests.c Engine/src/{options,source/field_assembler,sound/sound,sound/loudness,format/format,format/look}.c -o "$LOGS/engine-tests"
    "$LOGS/engine-tests"
}
# The Swift tests, always as this Mac's own kind. `swift test` runs one thing at a time, so this starts them itself.
classes() { sed -n 's/^final class \([A-Za-z]*\): XCTestCase.*/\1/p' "Tests/$1"/*.swift; }
swift_tests() { # target, then its classes
    local target="$1" bundle="build/swift-tests/debug/$1.xctest" names; shift
    [ -d "$bundle" ] || bundle=build/swift-tests/debug/TapeBridgePackageTests.xctest # older Xcode puts every target in one
    names=$(printf "$target.%s\n" "$@" | paste -sd, -)
    TAPEBRIDGE_ENGINE="$ENGINE" xcrun xctest -XCTest "$names" "$bundle"
}
app_logic() { swift_tests TapeBridgeKitTests $(classes TapeBridgeKitTests); }
app_recording() { swift_tests TapeBridgeTests CaptureControllerTests; }
app_clips() { swift_tests TapeBridgeTests ClipEditorTests; }
app_others() { swift_tests TapeBridgeTests $(classes TapeBridgeTests | grep -vxE 'CaptureControllerTests|ClipEditorTests'); } # so a new class can't be forgotten
python_tests() { # with Homebrew hidden, so a part missing from the app can't go unnoticed
    local alone='(version 1)(allow default)(deny file-read* process-exec* (subpath "/opt/homebrew") (subpath "/usr/local"))'
    if sandbox-exec -p "$alone" /bin/ls /opt/homebrew /usr/local >/dev/null 2>&1; then echo "Homebrew is not hidden"; return 1; fi
    python3 "$1" "$ENGINE" sandbox-exec -p "$alone" arch "-$ARCH"
}
recordings() { python_tests Engine/tests/recording_tests.py; }
clips() { python_tests Engine/tests/clip_tests.py; }

summary() { # Swift reports each bundle separately, so count its tests instead
    local swift_tests; swift_tests=$(grep -cE "^Test Case .* passed" "$1" || true)
    if [ "$swift_tests" -gt 0 ]; then echo "$swift_tests tests"; else grep -E '^PASS|^Ran' "$1" | tail -1 | sed -E 's/^PASS (engine|structure): //'; fi
}
ran_something() { [[ "$1" != app_* ]] || grep -qE "^Test Case .* passed" "$LOGS/$1"; }
FAILED=0; JOBS=(); ALL=(structure engine_units app_logic app_recording app_clips app_others recordings clips); NAMES=("${@:-${ALL[@]}}")
for name in "${NAMES[@]}"; do [[ " ${ALL[*]} " == *" $name "* ]] || { echo "There is no part called $name. The parts are: ${ALL[*]}" >&2; exit 2; }; done
if [[ "${NAMES[*]}" == *app_* ]]; then swift build --build-tests --scratch-path build/swift-tests >"$LOGS/build" 2>&1 || { cat "$LOGS/build" >&2; exit 1; }; fi
# All at once, except on a small Mac, which would fall behind the simulated tape: that plays in real time, as a real one does.
for name in "${NAMES[@]}"; do
    "$name" >"$LOGS/$name" 2>&1 & JOBS+=($!)
    [ "$(sysctl -n hw.ncpu)" -ge 8 ] && [ -z "${ONE_AT_A_TIME:-}" ] || wait $! || true
done
for i in "${!NAMES[@]}"; do
    if wait "${JOBS[$i]}" && ran_something "${NAMES[$i]}"; then echo "PASS ${NAMES[$i]}: $(summary "$LOGS/${NAMES[$i]}")"
    else FAILED=1; echo "FAIL ${NAMES[$i]}" >&2; grep -E "error:|couldn.t be loaded" "$LOGS/${NAMES[$i]}" | head -20 >&2 || true; tail -40 "$LOGS/${NAMES[$i]}" >&2; fi
done
exit $FAILED
