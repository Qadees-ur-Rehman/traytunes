#!/bin/bash
# Builds TubeBar.app into ./build (no paid developer account needed — ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/TubeBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/TubeBar "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
codesign --force --deep -s - "$APP"
echo "Built $APP  →  open it with: open $APP   (or drag it into /Applications)"
