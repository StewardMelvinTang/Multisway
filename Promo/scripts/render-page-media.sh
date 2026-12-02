#!/usr/bin/env bash
# Makes the landing page's trailer from the 4K launch cut, into Website/media. (The four feature
# loops are rendered on their own, on the page's background: scripts/render-page-loops.sh.) The
# trailer comes in two files. The small one is H.264, which every browser plays, sized for a phone; the page's markup
# names it. The 4K one is HEVC (10-bit, tagged hvc1); Website/site.js switches to it on a screen
# that can show the extra pixels, when the browser can decode it in hardware.
#
#   trailer.mp4            1920×1080, 60 fps, H.264 + AAC
#   trailer-4k.mp4         3840×2160, 60 fps, HEVC + AAC, two passes aimed just under the size cap
#   trailer-poster.jpg     1920×1080: the picture for link previews (og:image)
#   trailer-poster-2x.jpg  2560×1440: the frame the player shows first
#   No WebM or AV1: VP9 came out more than twice the size of H.264 for the clips, and AV1 at 4K
#   has no hardware decoder on most Macs.
#
# Cloudflare refuses a deploy with any file over 25 MiB, so the 4K trailer's bitrate is worked out
# from its length to land near 24.6 MB, and the script fails if a file comes out over the limit.
#
# Nothing is rendered here: everything is cut from out/launch-4k-master.mp4, so run
# scripts/render-launch-4k.sh first.
# Needs ffmpeg with libx264 and libx265 (brew install ffmpeg). The two HEVC passes over the trailer
# are the slow part.
set -euo pipefail

cd "$(dirname "$0")/.."
master="out/launch-4k-master.mp4"
still="out/launch-4k-poster.png"
[[ -s "$master" && -s "$still" ]] || { echo "Run scripts/render-launch-4k.sh first." >&2; exit 1; }

media="../Website/media"
mkdir -p "$media"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

limit=$((25 * 1024 * 1024))   # Cloudflare's limit for one file
aim=24600000                  # bytes: what the 4K trailer is aimed at
audio_k=160
x264=(-c:v libx264 -preset slow -pix_fmt yuv420p)
x265=(-c:v libx265 -preset slow -pix_fmt yuv420p10le -tag:v hvc1)
quiet="log-level=error"

# The trailer.
ffmpeg -y -loglevel error -i "$master" -vf "scale=1920:1080:flags=lanczos" "${x264[@]}" -crf 21 -c:a aac -b:a ${audio_k}k -movflags +faststart "$media/trailer.mp4"
seconds=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$master")
video_k=$(python3 -c "print(int($aim * 8 / $seconds / 1000 - $audio_k - 12))")  # 12 kbit/s for the container
echo "== trailer-4k: $seconds s, video at $video_k kbit/s"
ffmpeg -y -loglevel error -i "$master" "${x265[@]}" -b:v ${video_k}k -x265-params "$quiet:pass=1:stats=$work/x265.log" -an -f null /dev/null
ffmpeg -y -loglevel error -i "$master" "${x265[@]}" -b:v ${video_k}k -x265-params "$quiet:pass=2:stats=$work/x265.log" -c:a aac -b:a ${audio_k}k -movflags +faststart "$media/trailer-4k.mp4"
ffmpeg -y -loglevel error -i "$still" -vf "scale=1920:1080:flags=lanczos" -q:v 3 "$media/trailer-poster.jpg"
ffmpeg -y -loglevel error -i "$still" -vf "scale=2560:1440:flags=lanczos" -q:v 3 "$media/trailer-poster-2x.jpg"

find "$media" -name '._*' -delete 2>/dev/null || true
ls -l "$media"
for f in "$media"/*; do
  size=$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f")
  [[ $size -le $limit ]] || { echo "$f is $size bytes, over Cloudflare's 25 MiB limit for one file." >&2; exit 1; }
done
