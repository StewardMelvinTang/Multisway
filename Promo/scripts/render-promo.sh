#!/usr/bin/env bash
# Renders the 45 s promo (1920×1080, silent) and its poster into Website/media:
#   promo.mp4         H.264 for the page's "Watch the tour" player and for sharing
#   promo-poster.jpg  the frame the player shows before it plays
#
# Needs ffmpeg (brew install ffmpeg). The master goes to out/ (ignored by Git).
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh

out="out"
media="../Website/media"
mkdir -p "$out" "$media"

npx remotion render promo "$out/promo-master.mp4" --codec=h264 --crf=10 --log=error
ffmpeg -y -loglevel error -i "$out/promo-master.mp4" -c:v libx264 -preset slow -crf 20 -pix_fmt yuv420p -movflags +faststart -an "$media/promo.mp4"
npx remotion still promo "$out/promo-poster.png" --frame=520 --log=error
ffmpeg -y -loglevel error -i "$out/promo-poster.png" -q:v 4 "$media/promo-poster.jpg"

find "$media" -name '._*' -delete 2>/dev/null || true
ls -lh "$media"/promo*
