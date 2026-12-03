#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/MumuDesk.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp assets/AppIcon.icns setup-permissions.sh authorize-sleep.applescript LICENSE "$app/Contents/Resources/"
swiftc -O -target "$(uname -m)-apple-macos13.0" main.swift Sources/*.swift -o "$app/Contents/MacOS/MumuDesk"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "已构建 $app"
