#!/usr/bin/env bash
# Renders the promo (1920×1080, 60 fps, about 80 s, with music) and its poster into out/:
#   promo.mp4         H.264 for sharing
#   promo-poster.jpg  a still
# The landing page played this as its "tour" until it switched to the launch cut's trailer, so the
# files no longer go to Website/media.
#
# Needs ffmpeg (brew install ffmpeg). out/ is ignored by Git.
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh
[[ -s public/music/funkee-monkeee-mixkit-1140.mp3 ]] || scripts/fetch-music.sh

out="out"
media="out"
mkdir -p "$out" "$media"

npx remotion render promo "$out/promo-master.mp4" --codec=h264 --crf=12 --audio-codec=aac --audio-bitrate=192k --log=error
ffmpeg -y -loglevel error -i "$out/promo-master.mp4" -c:v libx264 -preset slow -crf 21 -pix_fmt yuv420p -c:a aac -b:a 160k -movflags +faststart "$media/promo.mp4"
npx remotion still promo "$out/promo-poster.png" --frame=2200 --log=error  # the tab bar isolated on its panel, with its caption
ffmpeg -y -loglevel error -i "$out/promo-poster.png" -q:v 4 "$media/promo-poster.jpg"

find "$media" -name '._*' -delete 2>/dev/null || true
ls -lh "$media"/promo*
