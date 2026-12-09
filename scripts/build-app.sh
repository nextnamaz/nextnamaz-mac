#!/bin/bash
# Builds build/NextNamaz.app (Apple silicon and Intel in one) and build/NextNamaz.zip.
# Needs Xcode. The app is signed ad hoc, not with a Developer ID: install.sh
# downloads it with curl, which macOS does not quarantine, so it opens anyway.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/NextNamaz"

APP=build/NextNamaz.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/NextNamaz"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - --timestamp=none "$APP"

(cd build && ditto -c -k --keepParent NextNamaz.app NextNamaz.zip)
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/NextNamaz")) and build/NextNamaz.zip"
