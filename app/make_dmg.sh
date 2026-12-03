#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Amazshot.app
DMG=build/Amazshot.dmg
[ -d "$APP" ] || { echo "Build first: RELEASE=1 NO_OPEN=1 ./build.sh" >&2; exit 1; }
SIGNATURE=$(codesign --verify --strict "$APP" 2>&1 && codesign -dvv "$APP" 2>&1 || true)
grep -qx "Authority=Amazshot Release" <<<"$SIGNATURE" || {
    echo "error: $APP is not signed with the Amazshot Release certificate. Build releases with RELEASE=1 NO_OPEN=1 ./build.sh" >&2
    exit 1
}
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Amazshot.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname Amazshot -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
echo "Built: $DMG"
