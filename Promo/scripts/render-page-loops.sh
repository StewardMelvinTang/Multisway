#!/usr/bin/env bash
# Renders the landing page's four clips (compositions `v5-clip-*`, src/v5/clips.tsx) into Website/media. Three are chapters of
# the film that loop, without the headline and the hint chips, whose words stand on the page; `stack` has a scene of its own
# (src/v5/stackclip.tsx). Every clip comes in four files:
#   <name>.mp4                1440×714, 30 fps, H.264: the file the markup names
#   <name>-4k.mp4             3840×1904, 60 fps, HEVC (10-bit, hvc1): site.js switches to it on a screen that can show it
#   <name>-poster-2240.webp   shown before the clip plays, and instead of it with Reduce Motion
#   <name>-poster-1120.webp   the same for phones
# `stack` begins with two free windows, and its poster is that first picture. For Reduce Motion it has two more, `stack-still-*`: the finished stacks.
# Everything is tagged BT.709; the posters are made from the rendered frames, not from the video, so their colours are exact.
#
#   scripts/render-page-loops.sh                         all four in 4K
#   CLIPS="move" scripts/render-page-loops.sh            some of them
#   SCALE=0.75 MEDIA=/tmp/x scripts/render-page-loops.sh  a quick look, somewhere else (without the 4K files; its frames go to out/page-0.75)
#
# The frames stay in $OUT/<name>.frames (default out/page), the poster's in $OUT/<name>.poster.png, and are not rendered again if they are there. When
# the film's code is newer than they are, the script stops and says so: delete the folder, or set REUSE=1 if the change does not touch the clips.
# A clip is rendered in passages of 180 frames (scripts/render-v5.sh): the extra motion-blur pictures of a whole one take 60 GB.
# Needs ffmpeg with libx264 and libx265, cwebp, bun, and Python with numpy, scipy and Pillow.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh

clips=${CLIPS:-"stack switch shape move"}
scale=${SCALE:-2}
media=${MEDIA:-"../Website/media"}
if [[ "$scale" == 2 ]]; then out=${OUT:-"out/page"}; else out=${OUT:-"out/page-$scale"}; fi
procs=${PROCS:-3}
limit=$((25 * 1024 * 1024))   # Cloudflare's limit for one file
aim_4k=8700000                # bytes: the most a 4K clip is aimed at (the page allows 9 MB each)
passage=180
mkdir -p "$media" "$out"
media=$(cd "$media" && pwd)
out=$(cd "$out" && pwd)
# One folder, one size: frames of another size would be enlarged without a word.
if [[ -e "$out/scale" && "$(cat "$out/scale")" != "$scale" ]]; then echo "$out holds frames at scale $(cat "$out/scale"), not $scale: name another folder with OUT=." >&2; exit 1; fi
echo "$scale" > "$out/scale"
if [[ -d "$out/bundle" && -z "${REUSE:-}" && -n "$(find src -name '*.ts*' -newer "$out/bundle/index.html" -print -quit)" ]]; then
  echo "The film's code has changed since $out was rendered. Delete that folder to render again, or set REUSE=1 to use what is there." >&2; exit 1
fi

# The most motion-blur samples a frame gets (more where a pill opens), and the frame of the poster: nothing moves, and it shows what the clip is about.
samples_of() { case $1 in stack) echo 21 ;; *) echo 13 ;; esac; }
# (Shape's has two thin blue lines, the last of the rings that run round a window as it lands. The page shows the same frame drawn without them: `Seat` in
# src/v5/shape.tsx left out. After a full new render, make $OUT/shape.poster.png that way again.)
poster_of() { case $1 in stack) echo 0 ;; switch) echo 330 ;; shape) echo 265 ;; move) echo 386 ;; esac; }
pngs() { find "$1" -maxdepth 1 -name '[0-9]*.png' 2>/dev/null | wc -l | tr -d ' '; }

render() {
  local c=$1 n a b p f
  n=$( (bun -e "import { clipFrames } from './src/v5/clips.tsx'; console.log(clipFrames('$c'))" 2>/dev/null || true) | head -1)
  [[ "$n" =~ ^[0-9]+$ ]] || { echo "could not read the length of $c" >&2; exit 1; }
  [[ $(pngs "$out/$c.frames") == "$n" ]] && return
  if [[ ! -d "$out/bundle" ]]; then npx remotion bundle src/index.ts --out-dir "$out/bundle" --log=error > /dev/null; fi
  for (( a = 0; a < n; a += passage )); do
    b=$(( a + passage - 1 )); (( b > n - 1 )) && b=$(( n - 1 ))
    p="$out/$c-$(printf %03d "$a")"
    [[ $(pngs "$p.frames") == $(( b - a + 1 )) ]] && continue
    V5_BUNDLE="$out/bundle" V5_ENCODE=0 V5_PNG=2 scripts/render-v5.sh --comp "v5-clip-$c" --from "f$a" --to "f$b" --procs "$procs" --scale "$scale" --subframes "$(samples_of "$c")" --keep --out "$p.mp4" > "$p.log" 2>&1 < /dev/null \
      || { tail -3 "$p.log" >&2; exit 1; }
  done
  mkdir -p "$out/$c.part"
  for (( a = 0; a < n; a += passage )); do
    for f in "$out/$c-$(printf %03d "$a").frames"/[0-9]*.png; do b=$(basename "$f" .png); mv "$f" "$out/$c.part/$(printf %06d $(( 10#$b + a ))).png"; done
  done
  cp "$out/$c.part/$(printf %06d "$(poster_of "$c")").png" "$out/$c.poster.png"   # (before the lens: a still picture is sharp all over)
  # The film's lens, where the clip has it (src/v5/clips.tsx, `clipFocus`).
  (bun scripts/v5-focus.ts "$c" 2>/dev/null || true) > "$out/$c.focus.json"
  if [[ "$(head -c 2 "$out/$c.focus.json")" != "{}" ]]; then
    python3 scripts/v5-focus.py "$out/$c.focus.json" "$out/$c.part" "$out/$c.lens"
    mv "$out/$c.lens"/[0-9]*.png "$out/$c.part/"
  fi
  [[ $(pngs "$out/$c.part") == "$n" ]] || { echo "$c: frames are missing" >&2; exit 1; }
  mv "$out/$c.part" "$out/$c.frames"
}

to709="flags=lanczos+accurate_rnd+full_chroma_int+full_chroma_inp:out_color_matrix=bt709:out_range=tv"
tags=(-colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv -an -movflags +faststart)
for c in $clips; do
  render "$c"
  frames="$out/$c.frames"
  ffmpeg -y -loglevel error -framerate 60 -i "$frames/%06d.png" -vf "select='not(mod(n,2))',setpts=N/30/TB,scale=1440:714:$to709,format=yuv420p" -r 30 \
    -c:v libx264 -preset veryslow -tune film -profile:v high -level 4.0 -crf 25 -x264-params aq-mode=3:colorprim=bt709:transfer=bt709:colormatrix=bt709:range=tv "${tags[@]}" "$media/$c.mp4"
  if [[ "$scale" == 2 ]]; then
    # Two passes to a size: by quality alone the fine grain of the backdrop takes 11 to 21 MB a clip.
    n=$(pngs "$frames")
    k=$(python3 -c "print(min(7000, int($aim_4k * 8 / ($n / 60) / 1000)))")
    x265=(-vf "scale=3840:1904:$to709,format=yuv420p10le" -c:v libx265 -preset slow -b:v "${k}k" -tag:v hvc1)
    how="log-level=error:aq-mode=3:colorprim=bt709:transfer=bt709:colormatrix=bt709:range=limited:bframes=8:stats=$out/$c.x265"
    ffmpeg -y -loglevel error -framerate 60 -i "$frames/%06d.png" "${x265[@]}" -x265-params "$how:pass=1" -an -f null /dev/null
    ffmpeg -y -loglevel error -framerate 60 -i "$frames/%06d.png" "${x265[@]}" -x265-params "$how:pass=2" "${tags[@]}" "$media/$c-4k.mp4"
    rm -f "$out/$c.x265" "$out/$c.x265.cutree"
  fi
  still="$out/$c.poster.png"
  python3 scripts/page-still.py "$still" "$c-poster" "$media"   # (both sizes, in the tones a browser gives the video)
  if [[ "$c" == stack ]]; then
    # Frame 600, when the last app has come: drawn once more, without the pointer.
    if [[ ! -e "$out/stack.still.png" ]]; then
      npx remotion still "$out/bundle" v5-clip-stack "$out/stack.still.png" --frame=600 --props='{"clip":"stack","samples":1,"bare":true}' --scale="$scale" --gl=angle \
        --chromium-flags='{"disable-gpu-rasterization":true}' --log=error > /dev/null
    fi
    python3 scripts/page-still.py "$out/stack.still.png" stack-still "$media"
  fi
  echo "== $c"
done

find "$media" -name '._*' -delete 2>/dev/null || true
ls -l "$media"
for f in "$media"/*; do
  size=$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f")
  [[ $size -le $limit ]] || { echo "$f is $size bytes, over Cloudflare's 25 MiB limit for one file." >&2; exit 1; }
done
