#!/usr/bin/env bash
# Renders the landing page's four feature loops (composition `page-loop`, src/launch/page.tsx) into
# Website/media. Each is a chapter of the launch cut drawn on the page's own background, in a light
# and a dark version, and loops without a fade. Every loop comes in three files per theme:
#   <name>-<theme>.mp4          1440×714, 30 fps, H.264: the file the markup names
#   <name>-<theme>-4k.mp4       3840×1904, 60 fps, HEVC (10-bit, hvc1): site.js switches to it on a
#                               screen that can show it
#   <name>-<theme>-poster.jpg   2240×1111: shown before the loop plays, and instead of it with
#                               Reduce Motion
# The header strip is cut off the top, as before (the loops draw no header, so it is only background).
# Everything is tagged BT.709 so the background decodes to the page's colour; the posters are made
# from stills, not from video frames, for the same reason.
#
#   scripts/render-page-loops.sh                  all four, both themes, at 4K (about an hour)
#   CLIPS="move" THEMES="dark" scripts/render-page-loops.sh      some of them
#   SCALE=0.5 MEDIA=/tmp/x scripts/render-page-loops.sh          a quick look, somewhere else
# Needs ffmpeg with libx264 and libx265 (brew install ffmpeg).
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh

clips=${CLIPS:-"stack switch shape move"}
themes=${THEMES:-"light dark"}
scale=${SCALE:-2}
media=${MEDIA:-"../Website/media"}
out="out/page"
mkdir -p "$media" "$out"

limit=$((25 * 1024 * 1024))   # Cloudflare's limit for one file
tags=(-colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv)
x264=(-c:v libx264 -preset slow -pix_fmt yuv420p "${tags[@]}")
x265=(-c:v libx265 -preset slow -pix_fmt yuv420p10le -tag:v hvc1 -x265-params log-level=error "${tags[@]}")
# Everything below the header strip: 1904 of 2160 rows, from row 256 (the same share at any scale).
crop="crop=iw:trunc(ih*119/270)*2:0:trunc(ih*16/135)"

# Poster times, in T from the loop's first frame: the same moments the page showed before.
poster_at() {
  case $1 in stack) echo 70.5 ;; switch) echo 160.5 ;; shape) echo 120.9 ;; move) echo 127.2 ;; esac
}

for theme in $themes; do
  for clip in $clips; do
    master="$out/$clip-$theme.mp4"
    npx remotion render page-loop "$master" --props="{\"clip\":\"$clip\",\"theme\":\"$theme\"}" --scale="$scale" --codec=h264 --crf=10 --color-space=bt709 --muted --concurrency=3 --log=error
    ffmpeg -y -loglevel error -i "$master" -vf "$crop,fps=30,scale=1440:714:flags=lanczos" "${x264[@]}" -crf 22 -movflags +faststart -an "$media/$clip-$theme.mp4"
    ffmpeg -y -loglevel error -i "$master" -vf "$crop" "${x265[@]}" -crf 23 -movflags +faststart -an "$media/$clip-$theme-4k.mp4"
    echo "== $clip ($theme)"
  done
  # One bundle and one browser per theme for the posters.
  for clip in $clips; do
    at=$(poster_at "$clip")
    LOOP=$clip THEME=$theme node scripts/stills.mjs "$out" "$scale" "$at" > /dev/null
    ffmpeg -y -loglevel error -i "$out/$clip-$theme-t$at.png" -vf "$crop,scale=2240:1111:flags=lanczos" -q:v 4 "$media/$clip-$theme-poster.jpg"
  done
done

find "$media" "$out" -name '._*' -delete 2>/dev/null || true
ls -l "$media"
for f in "$media"/*; do
  size=$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f")
  [[ $size -le $limit ]] || { echo "$f is $size bytes, over Cloudflare's 25 MiB limit for one file." >&2; exit 1; }
done
