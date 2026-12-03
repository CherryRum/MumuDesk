#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
image="build/MumuDesk-$version-$(uname -m).dmg"
stage=$(/usr/bin/mktemp -d)
trap '/bin/rm -rf "$stage"' EXIT
ditto build/MumuDesk.app "$stage/MumuDesk.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -volname "MumuDesk $version" -srcfolder "$stage" -format UDZO "$image"
hdiutil verify "$image" >/dev/null
(cd build && shasum -a 256 "$(basename "$image")") > "$image.sha256"
echo "$image"
