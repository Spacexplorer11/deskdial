#!/bin/bash
# Builds build/DeskDial.app, signed with this Mac's Apple Development certificate so macOS keeps
# its permissions between builds. Without a certificate it signs ad hoc, and macOS asks for the
# permissions again after each rebuild.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/DeskDial.app
IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
xcrun clang -O2 -Wall -target arm64-apple-macos27.0 -c Sources/Render.c -o build/Render.o
xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos27.0 -module-name DeskDial \
    -import-objc-header Sources/Bridge.h Sources/*.swift build/Render.o -o "$APP/Contents/MacOS/DeskDial"
# actool leaves a helper running in the folder it was started from, and later builds fail if that
# folder is deleted. So start it from /.
ROOT=$PWD
(cd / && xcrun actool "$ROOT/DeskDial.icon" --compile "$ROOT/$APP/Contents/Resources" --app-icon DeskDial \
    --platform macosx --minimum-deployment-target 27.0 --output-partial-info-plist "$ROOT/build/icon.plist" \
    --errors --warnings) >build/icon.log || { cat build/icon.log >&2; exit 1; }
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $PWD/$APP"
