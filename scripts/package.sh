#!/bin/bash
# Makes the files to publish: dist/TapeBridge-macOS.zip and dist/TapeBridge-third-party-sources.zip.
#
#   SIGN_IDENTITY   default: the first Developer ID Application certificate in your keychain
#   NOTARY_PROFILE  if set, sends the app to Apple to be notarized, so it opens without warnings elsewhere.
#                   Create one first with: xcrun notarytool store-credentials
set -euo pipefail
cd "$(dirname "$0")/.."
APP=build/TapeBridge.app; ZIP=dist/TapeBridge-macOS.zip
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
fi
[ -n "$SIGN_IDENTITY" ] || echo "No Developer ID found, so this app will only open normally on this Mac." >&2
SIGN_IDENTITY="${SIGN_IDENTITY:--}" ./scripts/build.sh

mkdir -p dist
rm -f "$ZIP" dist/TapeBridge-third-party-sources.zip
zip_app() { ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"; }
zip_app
if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    zip_app
    spctl --assess --type execute --verbose "$APP"
fi
# The app contains GPL and LGPL programs, so their source is published beside it.
zip -q -j dist/TapeBridge-third-party-sources.zip build/deps/sources/*.tar.* scripts/build-dependencies.sh THIRD_PARTY_NOTICES.md
ls -lh dist
