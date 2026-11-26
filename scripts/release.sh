#!/usr/bin/env bash
# Builds a universal (Apple silicon + Intel), ad-hoc signed Wallflow.app and zips it for a
# GitHub release.  Usage: scripts/release.sh 2.0.0  →  build/Wallflow-2.0.0.zip
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release.sh <version>}"

swift build -c release --product Wallflow --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Wallflow"

APP=build/Wallflow.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Wallflow"
sed -e "s|<key>CFBundleShortVersionString</key><string>[^<]*</string>|<key>CFBundleShortVersionString</key><string>$VERSION</string>|" \
    Resources/Info.plist > "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

ZIP="build/Wallflow-$VERSION.zip"
rm -f "$ZIP"
# ditto keeps the bundle's signature and extended attributes intact.
ditto -c -k --keepParent "$APP" "$ZIP"
lipo -archs "$APP/Contents/MacOS/Wallflow"
shasum -a 256 "$ZIP"
