#!/usr/bin/env bash
# Builds Wallflow.app (ad-hoc signed) and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Wallflow
BIN="$(swift build -c release --show-bin-path)/Wallflow"

APP=build/Wallflow.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Wallflow"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

DEST="$HOME/Applications/Wallflow.app"
mkdir -p "$HOME/Applications"
pkill -x Wallflow 2>/dev/null || true
rm -rf "$DEST"
cp -R "$APP" "$DEST"
echo "Installed $DEST"
