#!/bin/bash
# Builds TapeBridge.app for Apple Silicon and Intel, and signs it.
#
#   APP            where to put it         (default build/TapeBridge.app)
#   ARCHS          what to build for       (default "arm64 x86_64")
#   SIGN_IDENTITY  who to sign as          (default "-", which only works well on this Mac;
#                                           scripts/package.sh uses your Developer ID)
set -euo pipefail
cd "$(dirname "$0")/.."
FINISHED="${APP:-build/TapeBridge.app}"
export ARCHS="${ARCHS:-arm64 x86_64}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
MACOS=13.0
DEPS=build/deps/universal

fail() { echo "$*" >&2; exit 1; }
for tool in clang swift make git; do command -v "$tool" >/dev/null || fail "Missing $tool. Run: xcode-select --install"; done
./scripts/build-dependencies.sh

# --- Compile ---

arch_flags=(); for arch in $ARCHS; do arch_flags+=(-arch "$arch"); done
build_engine() {
    clang -std=gnu11 -Wall -Wextra -Wshadow -Werror -O2 "${arch_flags[@]}" "-mmacosx-version-min=$MACOS" \
        -IEngine/src -I"$DEPS" Engine/src/{,*/}*.c "$DEPS/libusb-1.0.0.dylib" -Wl,-rpath,@executable_path/../Frameworks -o build/usbtv-capture
}
build_app() { # arch
    swift build -c release --product TapeBridge --triple "$1-apple-macosx$MACOS" --scratch-path "build/swift-$1" >"build/swift-$1.log" 2>&1 ||
        { grep -E 'error|warning' "build/swift-$1.log" >&2; exit 1; }
}
mkdir -p build
jobs=(); build_engine & jobs+=($!)
for arch in $ARCHS; do build_app "$arch" & jobs+=($!); done
for job in "${jobs[@]}"; do wait "$job"; done

# --- Assemble out of sight, so the last good build stays usable until this one is finished ---

STAGING=$(mktemp -d build/staging.XXXXXX); trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/TapeBridge.app"; CONTENTS="$APP/Contents"
mkdir -p "$CONTENTS"/{MacOS,Helpers,Frameworks,Resources/Licenses}
slices=(); for arch in $ARCHS; do slices+=("build/swift-$arch/release/TapeBridge"); done
lipo -create "${slices[@]}" -output "$CONTENTS/MacOS/TapeBridge"
mv build/usbtv-capture "$CONTENTS/Helpers/"
cp "$DEPS/ffmpeg" "$DEPS/ffprobe" "$CONTENTS/Helpers/"
cp "$DEPS/libusb-1.0.0.dylib" "$CONTENTS/Frameworks/"
cp Sources/TapeBridge/Resources/Info.plist "$CONTENTS/"
cp Sources/TapeBridge/Resources/TapeBridge.icns LICENSE THIRD_PARTY_NOTICES.md "$CONTENTS/Resources/"
cp "$DEPS"/licenses/* "$CONTENTS/Resources/Licenses/"

# --- Sign, from the inside out ---

if [ "$SIGN_IDENTITY" = - ]; then
    sign=(codesign --force --sign -)
else
    sign=(codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp)
fi
"${sign[@]}" "$CONTENTS/Frameworks/libusb-1.0.0.dylib" "$CONTENTS"/Helpers/* 2>/dev/null || fail "Signing failed"
"${sign[@]}" --entitlements Sources/TapeBridge/Resources/TapeBridge.entitlements "$APP" 2>/dev/null || fail "Signing failed"
codesign --verify --deep --strict "$APP"

# --- Check that it will run on someone else's Mac ---

for file in "$CONTENTS"/MacOS/* "$CONTENTS"/Helpers/* "$CONTENTS"/Frameworks/*; do
    lipo "$file" -verify_arch $ARCHS || fail "$file isn't built for $ARCHS"
    if otool -L "$file" | awk '/^\t/ {print $1}' | grep -vE '^(/usr/lib/|/System/|@rpath/)'; then fail "$file depends on something outside the app"; fi
    for needs in $(vtool -show-build "$file" | awk '/minos/ {print $2}'); do [ "$needs" = "$MACOS" ] || fail "$file needs macOS $needs, not $MACOS"; done
done
rm -rf "$FINISHED"; mkdir -p "$(dirname "$FINISHED")"; mv "$APP" "$FINISHED"
echo "Built $FINISHED ($(du -sh "$FINISHED" | cut -f1 | tr -d ' ')) for $ARCHS, macOS $MACOS or later, signed by: $SIGN_IDENTITY"
