#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Amazshot.app"
SIGN_IDENTITY="${AMAZSHOT_SIGN_IDENTITY:--}"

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
codesign --force --sign "$SIGN_IDENTITY" "$APP" >/dev/null 2>&1 || codesign --force --sign - "$APP"

echo "Built: $APP"
[ "${NO_OPEN:-}" = "1" ] || open "$APP"
