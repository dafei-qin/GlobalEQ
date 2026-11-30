#!/bin/zsh
set -euo pipefail

# Generates Resources/AppIcon.png and Resources/AppIcon.icns from Resources/icon_source.png
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RES="$ROOT/Resources"
SET="$ROOT/.build/AppIcon.iconset"

swift "$ROOT/scripts/make_icon.swift" "$RES/icon_source.png" "$RES/AppIcon.png"

mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$RES/AppIcon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$RES/AppIcon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$RES/AppIcon.icns"
echo "✅ $RES/AppIcon.icns"
