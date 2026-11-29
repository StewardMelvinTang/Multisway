#!/usr/bin/env bash
# Makes the landing page's media from the launch cut, into Website/media:
#   trailer.mp4, trailer-poster.jpg   the 57 s trailer (1080p, with sound) and the frame shown first
#   stack / switch / shape            three silent feature clips: <name>.mp4 (H.264) and
#                                     <name>-poster.jpg. No WebM: for these clips VP9 came out
#                                     more than twice the size of H.264, which every browser plays.
#
# Nothing is rendered here: everything is cut from out/launch-master.mp4 and out/launch.mp4, so run
# scripts/render-launch.sh first. Each feature clip is one chapter of the launch cut at its full
# width, with only the strip that holds the chapter's header cut off the top, scaled to 1440×714 at
# 30 fps. The sides are not cropped: the launch cut's close-ups put the frame's left edge between two
# tabs, and a narrower crop would slice a tab's title.
# A chapter ends in a different state from where it starts, so each clip fades in from and out to
# the backdrop colour, and loops on that. The poster is a frame from the middle of the clip: the
# page shows it before the clip loads, and instead of the clip when Reduce Motion is on.
# Needs ffmpeg (brew install ffmpeg).
set -euo pipefail

cd "$(dirname "$0")/.."
master="out/launch-master.mp4"
[[ -s "$master" && -s out/launch.mp4 && -s out/launch-poster.png ]] || { echo "Run scripts/render-launch.sh first." >&2; exit 1; }

media="../Website/media"
mkdir -p "$media"

cp out/launch.mp4 "$media/trailer.mp4"
ffmpeg -y -loglevel error -i out/launch-poster.png -q:v 3 "$media/trailer-poster.jpg"

# The crop: everything below the header's strip (which ends at y 124).
crop="crop=1920:952:0:128"
# name, start (s), end (s), poster time (s). Times are within each chapter, after its header has
# arrived and before it leaves: Stack is bars 5–10, Switch 11–16, Shape 17–22 (src/launch/timeline.ts).
clip() {
  local name=$1 from=$2 to=$3 poster=$4
  local len; len=$(python3 -c "print(round($to - $from, 3))")
  local out_at; out_at=$(python3 -c "print(round($to - $from - 0.3, 3))")
  local vf="$crop,fps=30,scale=1440:714:flags=lanczos,fade=t=in:st=0:d=0.3:color=0x080C16,fade=t=out:st=$out_at:d=0.3:color=0x080C16"
  ffmpeg -y -loglevel error -ss "$from" -t "$len" -i "$master" -vf "$vf" -c:v libx264 -preset slow -crf 24 -pix_fmt yuv420p -movflags +faststart -an "$media/$name.mp4"
  ffmpeg -y -loglevel error -ss "$poster" -i "$master" -frames:v 1 -vf "$crop,scale=1440:714:flags=lanczos" -q:v 4 "$media/$name-poster.jpg"
  echo "== $name: $len s"
}
clip stack  9.20 19.76 11.55
clip switch 20.92 31.76 25.60
clip shape  32.92 43.84 36.95

find "$media" -name '._*' -delete 2>/dev/null || true
ls -lh "$media"
