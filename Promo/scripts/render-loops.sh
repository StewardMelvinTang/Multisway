#!/usr/bin/env bash
# Renders the five older loops into out/loops: <name>.mp4 (H.264), <name>.webm (VP9) and
# <name>-poster.jpg (frame 0). The landing page used them before it switched to clips cut from the
# launch cut (scripts/render-page-media.sh); nothing uses them now, so they no longer go to
# Website/media.
#
#   scripts/render-loops.sh                 all five
#   scripts/render-loops.sh hero tab-drag   just these
#
# Needs ffmpeg (brew install ffmpeg). out/ is ignored by Git.
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh

out="out/loops"
media="out/loops"
mkdir -p "$out" "$media"

ids=("$@")
[[ ${#ids[@]} -gt 0 ]] || ids=(hero stack-switch tab-drag shift-snap linked-resize)

for id in "${ids[@]}"; do
  echo "== $id"
  npx remotion render "$id" "$out/$id-master.mp4" --codec=h264 --crf=10 --log=error
  ffmpeg -y -loglevel error -i "$out/$id-master.mp4" -c:v libx264 -preset slow -crf 20 -pix_fmt yuv420p -movflags +faststart -an "$media/$id.mp4"
  ffmpeg -y -loglevel error -i "$out/$id-master.mp4" -c:v libvpx-vp9 -crf 33 -b:v 0 -row-mt 1 -deadline good -cpu-used 2 -an "$media/$id.webm"
  npx remotion still "$id" "$out/$id-poster.png" --frame=0 --log=error
  ffmpeg -y -loglevel error -i "$out/$id-poster.png" -q:v 4 "$media/$id-poster.jpg"
done

find "$media" -name '._*' -delete 2>/dev/null || true
ls -lh "$media"
