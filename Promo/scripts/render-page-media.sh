#!/usr/bin/env bash
# Makes the landing page's trailer from the finished film, into Website/media. (The four clips: scripts/render-page-loops.sh.)
#   trailer.mp4                1920×1080, 60 fps, H.264 + AAC: every browser plays it; the page's markup names it
#   trailer-1440p.mp4          2560×1440, 60 fps, HEVC (10-bit, hvc1) + AAC: site.js switches to it on a sharp screen
#   trailer-poster-2560.webp   the picture the player shows first: both stacks with their tab bars, no headline
#   trailer-poster-1280.webp   the same for phones
#   trailer-poster.jpg         1920×1004, for link previews: the same two stacks under "This is Multisway"
#
# Cloudflare refuses a deploy with any file over 25 MiB. At the film's 90.6 seconds that leaves 2.1 Mbit/s for the picture, too little
# for 4K at 60 fps; the player is at most 2640 device pixels wide, which 1440p all but fills. Both files are encoded in two passes to that size.
#
#   FILM=film.mp4 scripts/render-page-media.sh                     from the 4K film (default out/v5/film-4k60.mp4)
#   FILM=frames-dir AUDIO=mix.wav scripts/render-page-media.sh     from its frames, 000000.png ...
# Nothing is rendered here. Needs ffmpeg with libx264 and libx265, and cwebp.
set -euo pipefail
cd "$(dirname "$0")/.."
film=${FILM:-"out/v5/film-4k60.mp4"}
media=${MEDIA:-"../Website/media"}
[[ -e "$film" ]] || { echo "No film at $film: render it with scripts/render-v5.sh, or name it with FILM=." >&2; exit 1; }
mkdir -p "$media"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

limit=$((25 * 1024 * 1024))   # Cloudflare's limit for one file
aim=25600000                  # bytes: what each file is aimed at
audio_k=128
if [[ -d "$film" ]]; then
  picture=(-framerate 60 -i "$film/%06d.png"); sound=(-i "${AUDIO:?the sound for the frames}" -map 0:v -map 1:a)
  seconds=$(python3 -c "import os,sys; print(sum(f[:-4].isdigit() and f.endswith('.png') for f in os.listdir(sys.argv[1])) / 60)" "$film")
  still() { cp "$film/$(printf %06d "$1").png" "$2"; }
else
  picture=(-i "$film"); sound=(-map 0:v -map 0:a)
  seconds=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$film")
  still() { ffmpeg -y -loglevel error -i "$film" -vf "select=eq(n\,$1)" -frames:v 1 "$2"; }
fi
video_k=$(python3 -c "print(int($aim * 8 / $seconds / 1000 - $audio_k - 14))")  # 14 kbit/s for the container
to709="flags=lanczos+accurate_rnd+full_chroma_int+full_chroma_inp:out_color_matrix=bt709:out_range=tv"
tags=(-colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv)
# Apple's encoder where there is one: ffmpeg's own needs more for the same sound.
aac=aac; if ffmpeg -hide_banner -encoders 2>/dev/null | grep -q aac_at; then aac=aac_at; fi
sounds=(-c:a "$aac" -b:a "${audio_k}k" -ar 48000 -shortest -movflags +faststart)

# (The levels are what older phones decode in hardware.)
small() {
  local x264=(-vf "scale=1920:1080:$to709,format=yuv420p" -c:v libx264 -preset veryslow -tune film -profile:v high -level 4.2 -b:v "${video_k}k" -maxrate 9M -bufsize 18M -g 300 -x264-params aq-mode=3:colorprim=bt709:transfer=bt709:colormatrix=bt709:range=tv -passlogfile "$work/x264" "${tags[@]}")
  ffmpeg -y -loglevel error "${picture[@]}" "${x264[@]}" -pass 1 -an -f null /dev/null
  ffmpeg -y -loglevel error "${picture[@]}" "${sound[@]}" "${x264[@]}" -pass 2 "${sounds[@]}" "$media/trailer.mp4"
}
sharp() {
  local x265=(-vf "scale=2560:1440:$to709,format=yuv420p10le" -c:v libx265 -preset slow -b:v "${video_k}k" -tag:v hvc1 "${tags[@]}")
  local how="log-level=error:aq-mode=3:colorprim=bt709:transfer=bt709:colormatrix=bt709:range=limited:keyint=300:bframes=8:ref=5:rc-lookahead=60:stats=$work/x265"
  ffmpeg -y -loglevel error "${picture[@]}" "${x265[@]}" -x265-params "$how:pass=1" -an -f null /dev/null
  ffmpeg -y -loglevel error "${picture[@]}" "${sound[@]}" "${x265[@]}" -x265-params "$how:pass=2" "${sounds[@]}" "$media/trailer-1440p.mp4"
}
posters() {
  still 424 "$work/player.png"   # 7.07 s
  still 540 "$work/link.png"     # 9.00 s
  # The player's picture is cut tighter, so that the tab bars are in the first view of a small laptop.
  ffmpeg -y -loglevel error -i "$work/player.png" -vf "crop=iw*14/15:ih*14/15:iw/30:ih/15" "$work/tight.png"
  cwebp -quiet -q 74 -m 6 -sharp_yuv -resize 2560 0 "$work/tight.png" -o "$media/trailer-poster-2560.webp"
  cwebp -quiet -q 78 -m 6 -sharp_yuv -resize 1280 0 "$work/tight.png" -o "$media/trailer-poster-1280.webp"
  # Most sites cut a link's picture to 1.91:1: cut here, from below, the headline stays whole.
  ffmpeg -y -loglevel error -i "$work/link.png" -vf "scale=1920:1080:flags=lanczos,crop=1920:1004:0:0" -q:v 3 "$media/trailer-poster.jpg"
}
parts=${PARTS:-"small sharp posters"}   # PARTS="posters" makes only some of them
for part in $parts; do echo "== $part ($video_k kbit/s) $(date +%H:%M)"; "$part"; done

find "$media" -name '._*' -delete 2>/dev/null || true
ls -l "$media"
for f in "$media"/*; do
  size=$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f")
  [[ $size -le $limit ]] || { echo "$f is $size bytes, over Cloudflare's 25 MiB limit for one file." >&2; exit 1; }
done
