#!/usr/bin/env bash
# Renders the studio cut (composition `studio`, src/studio/): several
# processes, each with --concurrency=1 over one contiguous range of frames, to lossless PNG frames;
# then one encode of all the frames in order (the join), the audio muxed in if given, H.264 out.
# One browser tab per process means every frame is drawn by the same kind of tab in frame order, so
# there is no "every Nth frame" pattern from tabs that draw differently.
#
#   scripts/render-studio.sh [--from X] [--to X] [--procs N] [--scale S] [--audio mix.wav]
#                            [--out file.mp4] [--props JSON] [--crf N] [--keep]
#
#   --from, --to  slice of the film; seconds (12, 44.5, 44.5s) or frames (f2650). Default: all.
#                 --to is inclusive.
#   --procs N     render processes (default 4).
#   --scale S     0.5 for a quick proxy (960x540). Default 1.
#   --audio WAV   muxed as AAC 320k, cut to the slice. Without it the output is silent.
#   --out FILE    the delivery file. Default: $STUDIO_RENDERS/studio[-slice].mp4, where STUDIO_RENDERS
#                 defaults to out/studio in this project (ignored by git).
#   --props JSON  input props for the composition, e.g. '{"blur":"off"}'.
#   --crf N       x264 quality (default 10; the light backdrop bands at higher values).
#   --keep        keep the PNG frames next to the output (<out>.frames/).
#
# Intermediate files go to $STUDIO_WORK (default: <out dir>/.work-<name>) and are deleted at the end
# unless --keep is given. Each process's log is kept in <out>.logs/.
set -euo pipefail
cd "$(dirname "$0")/.."

FPS=60
from=""
to=""
procs=4
scale=1
audio=""
out=""
props='{}'
crf=10
keep=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --from) from="$2"; shift 2 ;;
    --to) to="$2"; shift 2 ;;
    --procs) procs="$2"; shift 2 ;;
    --scale) scale="$2"; shift 2 ;;
    --audio) audio="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --props) props="$2"; shift 2 ;;
    --crf) crf="$2"; shift 2 ;;
    --keep) keep=1; shift ;;
    -h|--help) sed -n '2,27p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done

# The film's length, from the composition's own timeline.
total=$(bun -e 'import { FRAMES } from "./src/studio/timeline.ts"; console.log(FRAMES)')
to_frame() {
  local v="$1"
  if [[ "$v" == f* ]]; then echo "${v#f}"; return; fi
  v="${v%s}"
  python3 -c "import sys; print(round(float(sys.argv[1]) * $FPS))" "$v"
}
f0=0
f1=$((total - 1))
[[ -n "$from" ]] && f0=$(to_frame "$from")
[[ -n "$to" ]] && f1=$(to_frame "$to")
(( f1 > total - 1 )) && f1=$((total - 1))
(( f0 < 0 )) && f0=0
(( f1 < f0 )) && { echo "empty range $f0-$f1" >&2; exit 2; }
count=$((f1 - f0 + 1))

renders="${STUDIO_RENDERS:-out/studio}"
if [[ -z "$out" ]]; then
  name="studio"
  [[ -n "$from$to" ]] && name="studio-f${f0}-f${f1}"
  [[ "$scale" != "1" ]] && name="${name}-x${scale}"
  out="$renders/$name.mp4"
fi
mkdir -p "$(dirname "$out")"
base="${out%.mp4}"
work="${STUDIO_WORK:-$(dirname "$out")/.work-$(basename "$base")}"
rm -rf "$work"
mkdir -p "$work/frames" "$base.logs"
export TMPDIR="$work/tmp"
mkdir -p "$TMPDIR"

echo "studio: frames $f0-$f1 ($count), $procs processes, scale $scale -> $out"
t_start=$(date +%s)

# 1. One bundle for every process.
npx remotion bundle src/index.ts --out-dir "$work/bundle" --log=error >/dev/null
t_bundle=$(date +%s)

# 2. Contiguous ranges, one process each, --concurrency=1.
per=$(( (count + procs - 1) / procs ))
pids=()
k=0
for (( a = f0; a <= f1; a += per )); do
  b=$(( a + per - 1 )); (( b > f1 )) && b=$f1
  mkdir -p "$work/part$k"
  npx remotion render "$work/bundle" studio "$work/part$k" --sequence --image-format=png \
    --frames="$a-$b" --concurrency=1 --scale="$scale" --props="$props" --log=error \
    >"$base.logs/part$k.log" 2>&1 &
  pids+=($!)
  echo "  part $k: frames $a-$b (pid $!)"
  k=$((k + 1))
done
fail=0
for p in "${pids[@]}"; do wait "$p" || fail=1; done
if (( fail )); then echo "a render process failed; logs in $base.logs/" >&2; exit 1; fi
t_render=$(date +%s)

# 3. Gather the parts into one numbered sequence (moves, no copies) and check that every frame is there.
python3 - "$work" "$f0" "$f1" <<'PY'
import os, re, sys
work, f0, f1 = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
found = {}
for d in sorted(os.listdir(work)):
    if not d.startswith("part"):
        continue
    for f in os.listdir(os.path.join(work, d)):
        m = re.match(r"element-(\d+)\.png$", f)
        if m:
            found[int(m.group(1))] = os.path.join(work, d, f)
missing = [n for n in range(f0, f1 + 1) if n not in found]
if missing:
    sys.exit(f"missing frames: {missing[:20]}{'...' if len(missing) > 20 else ''}")
for n in range(f0, f1 + 1):
    os.rename(found[n], os.path.join(work, "frames", f"{n - f0:06d}.png"))
print(f"  joined {f1 - f0 + 1} frames")
PY

# 4. The delivery encode: BT.709, limited range, error-diffusion dither from 8-bit RGB to 4:2:0 so
#    the light backdrop does not band; high-quality x264.
audio_args=()
if [[ -n "$audio" ]]; then
  ss=$(python3 -c "print($f0 / $FPS)")
  dur=$(python3 -c "print($count / $FPS)")
  audio_args=(-ss "$ss" -t "$dur" -i "$audio" -map 0:v -map 1:a -c:a aac -b:a 320k -shortest)
fi
ffmpeg -y -loglevel error -framerate $FPS -i "$work/frames/%06d.png" ${audio_args[@]+"${audio_args[@]}"} \
  -vf "scale=out_color_matrix=bt709:out_range=tv:flags=accurate_rnd+full_chroma_int+full_chroma_inp:sws_dither=ed,format=yuv420p" \
  -c:v libx264 -preset slow -crf "$crf" -tune film -x264-params "aq-mode=3:deblock=-1,-1:colorprim=bt709:transfer=bt709:colormatrix=bt709:range=tv" \
  -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv \
  -movflags +faststart "$out"
t_encode=$(date +%s)

if (( keep )); then
  rm -rf "$base.frames"
  mv "$work/frames" "$base.frames"
fi
rm -rf "$work"
find "$(dirname "$out")" -name '._*' -delete 2>/dev/null || true

secs=$((t_render - t_bundle))
echo "studio: bundle $((t_bundle - t_start)) s, render $secs s ($(python3 -c "print(round($count / max($secs, 1), 2))") frames/s, $(python3 -c "print(round($secs * $procs / $count, 2))") s per frame per process), encode $((t_encode - t_render)) s"
ls -lh "$out"
