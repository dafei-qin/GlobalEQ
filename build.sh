#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/dist/GlobalEQ.app"

cd "$ROOT"
swift build -c release

BIN="$(swift build -c release --show-bin-path)/GlobalEQ"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GlobalEQ"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[[ -f "$ROOT/Resources/AppIcon.icns" ]] && cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/"

codesign --force --deep --sign - "$APP"

echo "✅ Built: $APP"
echo "Install: cp -R \"$APP\" /Applications/ && open /Applications/GlobalEQ.app"
