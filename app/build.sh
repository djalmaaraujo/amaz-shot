#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Amazshot.app"
SIGN_IDENTITY="${AMAZSHOT_SIGN_IDENTITY:--}"
RELEASE_IDENTITY="3052718293EFA51436BB5E3B2D985F767BC1DC62"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp Info.plist "$APP/Contents/"
[ -f AppIcon.icns ] && cp AppIcon.icns "$APP/Contents/Resources/"
[ -f menubar-mark.png ] && cp menubar-mark.png "$APP/Contents/Resources/"

swiftc -parse-as-library -swift-version 5 -O -o "$APP/Contents/MacOS/Amazshot" \
    Sources/Core/*.swift \
    Sources/App/*.swift \
    -framework SwiftUI -framework AppKit -framework ScreenCaptureKit -framework Carbon \
    -target arm64-apple-macos14.0

chmod 755 "$APP/Contents/MacOS/Amazshot"
if [ "${RELEASE:-}" = "1" ]; then
    codesign --force --sign "$RELEASE_IDENTITY" "$APP" || {
        echo "error: release signing failed. The \"Amazshot Release\" certificate ($RELEASE_IDENTITY) must be in the login keychain." >&2
        exit 1
    }
    codesign --verify --strict "$APP"
    grep -qi "certificate leaf = H\"$RELEASE_IDENTITY\"" <<<"$(codesign -d -r- "$APP" 2>&1)" || {
        echo "error: the designated requirement does not pin the release certificate." >&2
        exit 1
    }
else
    codesign --force --sign "$SIGN_IDENTITY" "$APP" >/dev/null 2>&1 || codesign --force --sign - "$APP"
fi

echo "Built: $APP"
[ "${NO_OPEN:-}" = "1" ] || open "$APP"
