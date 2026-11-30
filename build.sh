#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/dist/GlobalEQ.app"

cd "$ROOT"
# UNIVERSAL=1 ./build.sh builds a universal (arm64 + x86_64) binary for distribution.
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  BINS=()
  for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx14.2"
    BINS+=("$(swift build -c release --triple "$arch-apple-macosx14.2" --show-bin-path)/GlobalEQ")
  done
  BIN="$ROOT/.build/GlobalEQ-universal"
  lipo -create "${BINS[@]}" -output "$BIN"
else
  swift build -c release
  BIN="$(swift build -c release --show-bin-path)/GlobalEQ"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GlobalEQ"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[[ -f "$ROOT/Resources/AppIcon.icns" ]] && cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/"
for lproj in "$ROOT"/Resources/*.lproj(N); do cp -R "$lproj" "$APP/Contents/Resources/"; done

codesign --force --deep --sign - "$APP"

echo "✅ Built: $APP"
echo "Install: cp -R \"$APP\" /Applications/ && open /Applications/GlobalEQ.app"
