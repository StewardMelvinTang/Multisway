#!/usr/bin/env bash
# Renders a v5 composition (src/v5/; default `v5-switch`), forked from render-studio.sh: several
# processes, each with --concurrency=1 over one contiguous range of frames, to lossless PNG frames;
# then one encode of all the frames in order (the join), the audio muxed in if given, H.264 out.
# One browser tab per process means every frame is drawn by the same kind of tab in frame order, so
# there is no "every Nth frame" pattern from tabs that draw differently.
#
#   scripts/render-v5.sh [--comp ID] [--from X] [--to X] [--procs N] [--scale S] [--audio mix.wav]
#                            [--out file.mp4] [--props JSON] [--crf N] [--keep] [--subframes N]
#
#   --from, --to  slice of the film; seconds (12, 44.5, 44.5s) or frames (f2650). Default: all.
#                 --to is inclusive.
#   --comp ID     composition id (default v5-switch); its frame count is read from src/v5.
#   --procs N     render processes (default 3).
#   --scale S     0.5 for a quick proxy (960x540). Default 1.
#   --audio WAV   muxed as AAC 320k, cut to the slice. Without it the output is silent.
#   --out FILE    the delivery file. Default: $STUDIO_RENDERS/<comp>[-slice].mp4, where STUDIO_RENDERS
#                 defaults to out/v5 in this project (ignored by git).
#   --props JSON  input props for the composition, e.g. '{"blur":"off"}'.
#   --crf N       x264 quality (default 10; the light backdrop bands at higher values).
#   --keep        keep the PNG frames next to the output (<out>.frames/).
#   --subframes N (v5 and its slices) motion blur averaged outside the browser, up to N samples a
#                 frame: pass 1 renders every frame's centre sample (one copy of the scene per tab);
#                 scripts/v5-motion.py measures how far the picture moves between neighbouring frames
#                 (block matching, and the camera's exact travel from V5.tsx) and chooses each frame's
#                 count (1 when still); pass 2 renders only the extra samples of the moving frames
#                 (composition v5-sub, a job list); scripts/v5-average.py averages each frame's
#                 samples in linear light (a still pixel comes back exactly, whatever the count).
#
# Intermediate files go to $STUDIO_WORK (default: <out dir>/.work-<name>) and are deleted at the end
# unless --keep is given. Each process's log is kept in <out>.logs/.
set -euo pipefail
cd "$(dirname "$0")/.."

FPS=60
from=""
to=""
procs=3
comp=v5-switch
scale=1
audio=""
out=""
props='{}'
crf=10
keep=0
subframes=0
# Which renderer draws the page. It has to be the graphics chip's: the browser's own software renderer, the default, lays the glass filter
# of the stack bars (src/stage/appglass.tsx) over a pill's width in points, so on a screen drawn larger the pill's right end stayed clear.
gl="${V5_GL:-angle}"
# The page's layers are filled by the processor, only put together by the chip: at 4K the chip's store of letters now and then left scraps of
# other letters in a line of text (one still in eighteen). It looks the same and takes a seventh longer.
flags='{"disable-gpu-rasterization":true}'
[[ -n "${V5_FLAGS:-}" ]] && flags="$V5_FLAGS"
# V5_BUNDLE: a bundle made before, so that every passage of a long render is drawn from the same code and pictures. V5_ENCODE=0: frames only (with --keep).
bundle="${V5_BUNDLE:-}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --from) from="$2"; shift 2 ;;
    --to) to="$2"; shift 2 ;;
    --comp) comp="$2"; shift 2 ;;
    --procs) procs="$2"; shift 2 ;;
    --scale) scale="$2"; shift 2 ;;
    --audio) audio="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --props) props="$2"; shift 2 ;;
    --crf) crf="$2"; shift 2 ;;
    --keep) keep=1; shift ;;
    --subframes) subframes="$2"; shift 2 ;;
    -h|--help) sed -n '2,36p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done

# The film's length, from the composition's own timeline. bun prints the number and then may exit
# non-zero (the font loader's fetch fails outside a browser, for any module that reaches the type
# screen's code), so every case keeps the first line printed and ignores the exit status.
count_of() { (bun -e "$1" 2>/dev/null || true) | head -1; }
case "$comp" in
  v5-switch) total=$(count_of 'import { V5_SWITCH_FRAMES } from "./src/v5/V5Switch.tsx"; console.log(V5_SWITCH_FRAMES)') ;;
  v5-shape-move) total=$(count_of 'import { V5_SHAPE_MOVE_FRAMES } from "./src/v5/V5ShapeMove.tsx"; console.log(V5_SHAPE_MOVE_FRAMES)') ;;
  v5-open-stack) total=$(count_of 'import { V5_OPEN_STACK_FRAMES } from "./src/v5/V5OpenStack.tsx"; console.log(V5_OPEN_STACK_FRAMES)') ;;
  v5) total=$(count_of 'import { FRAMES } from "./src/v5/timeline.ts"; console.log(FRAMES)') ;;
  v5-card|v5-touch-displays|v5-end) total=$(count_of "import { sliceFrames, V5_SLICES } from './src/v5/V5.tsx'; console.log(sliceFrames(V5_SLICES['${comp#v5-}']))") ;;
  v5-clip-*) total=$(count_of "import { clipFrames } from './src/v5/clips.tsx'; console.log(clipFrames('${comp#v5-clip-}'))") ;;
  *) echo "unknown composition $comp" >&2; exit 2 ;;
esac
[[ "$total" =~ ^[0-9]+$ ]] || { echo "could not read the frame count of $comp" >&2; exit 2; }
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

renders="${STUDIO_RENDERS:-out/v5}"
if [[ -z "$out" ]]; then
  name="$comp"
  [[ -n "$from$to" ]] && name="$comp-f${f0}-f${f1}"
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

echo "$comp: frames $f0-$f1 ($count), $procs processes, scale $scale -> $out"
t_start=$(date +%s)

if (( subframes > 0 )); then
  # Pass 1 is the centre sample of every frame: one sample, no stacking.
  props=$(python3 -c "import json,sys; p=json.loads(sys.argv[1]); p.update(samples=1, blur='fixed'); print(json.dumps(p))" "$props")
fi

# 1. One bundle for every process.
if [[ -z "$bundle" ]]; then bundle="$work/bundle"; npx remotion bundle src/index.ts --out-dir "$bundle" --log=error >/dev/null; fi
t_bundle=$(date +%s)

# 2. Contiguous ranges, one process each, --concurrency=1.
per=$(( (count + procs - 1) / procs ))
pids=()
k=0
for (( a = f0; a <= f1; a += per )); do
  b=$(( a + per - 1 )); (( b > f1 )) && b=$f1
  mkdir -p "$work/part$k"
  npx remotion render ${V5_BROWSER:+--browser-executable="$V5_BROWSER"} "$bundle" "$comp" "$work/part$k" --sequence --image-format=png \
    --frames="$a-$b" --concurrency=1 --gl="$gl" --chromium-flags="$flags" --timeout=240000 --scale="$scale" --props="$props" --log=error \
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

# 3a. Pictures the browser took too early (scripts/v5-faults.py) are drawn again, up to three times.
for try in 1 2 3; do
  bad=$(python3 scripts/v5-faults.py frames "$work/frames")
  [[ -z "$bad" ]] && break
  same=1
  for i in $bad; do
    n=$((f0 + i)); rm -rf "$work/again"; mkdir -p "$work/again"
    npx remotion render ${V5_BROWSER:+--browser-executable="$V5_BROWSER"} "$bundle" "$comp" "$work/again" --sequence --image-format=png --frames="$n-$n" --concurrency=1 --gl="$gl" --chromium-flags="$flags" \
      --timeout=240000 --scale="$scale" --props="$props" --log=error >>"$base.logs/again.log" 2>&1
    new=$(ls "$work"/again/element-*.png); old="$work/frames/$(printf %06d "$i").png"
    if cmp -s "$new" "$old"; then echo "  frame $n is as it should be"; else same=0; mv "$new" "$old"; echo "  frame $n drawn again"; fi
  done
  (( same )) && break
done

# 3b. Motion blur outside the browser (--subframes): measure, render the extra samples, average.
frames="$work/frames"
if (( subframes > 0 )); then
  sub=v5-sub; key=slice
  case "$comp" in
    v5) slice=film ;;
    v5-card|v5-touch-displays|v5-end) slice="${comp#v5-}" ;;
    v5-clip-*) slice="${comp#v5-clip-}"; sub=v5-clip-sub; key=clip ;;
    *) echo "--subframes needs v5, a v5 slice or a clip" >&2; exit 2 ;;
  esac
  t_m0=$(date +%s)
  (bun scripts/v5-samples.ts camera "$slice" "$f0" "$f1" "$subframes" 2>/dev/null || true) >"$work/cam.txt"
  python3 scripts/v5-motion.py "$work/frames" "$work/cam.txt" "$subframes" "$work/jobs.json" "$work/counts.txt" "$f0"
  njobs=$(python3 -c "import json; print(len(json.load(open('$work/jobs.json'))))")
  t_sub0=$(date +%s)
  echo "  motion analysis: $((t_sub0 - t_m0)) s"
  if (( njobs > 0 )); then
    python3 - "$work" "$slice" "$procs" "$key" <<'PY2'
import json, sys
work, slice_, procs = sys.argv[1], sys.argv[2], int(sys.argv[3])
jobs = json.load(open(f"{work}/jobs.json"))
per = (len(jobs) + procs - 1) // procs
for k in range(procs):
    part = jobs[k * per:(k + 1) * per]
    if part:
        json.dump({sys.argv[4]: slice_, "jobs": part}, open(f"{work}/sub{k}.json", "w"))
PY2
    pids=()
    for pf in "$work"/sub*.json; do
      k=$(basename "$pf" .json)
      mkdir -p "$work/$k"
      nj=$(python3 -c "import json,sys; print(len(json.load(open(sys.argv[1]))['jobs']))" "$pf")
      npx remotion render ${V5_BROWSER:+--browser-executable="$V5_BROWSER"} "$bundle" "$sub" "$work/$k" --sequence --image-format=png --frames="0-$((nj - 1))" \
        --concurrency=1 --gl="$gl" --chromium-flags="$flags" --timeout=240000 --scale="$scale" --props="$pf" --log=error >"$base.logs/$k.log" 2>&1 &
      pids+=($!)
    done
    fail=0
    for p in "${pids[@]}"; do wait "$p" || fail=1; done
    if (( fail )); then echo "a sub-frame process failed; logs in $base.logs/" >&2; exit 1; fi
    # Gather the sub-frames in job order.
    python3 - "$work" "$procs" <<'PY2'
import json, os, re, sys
work, procs = sys.argv[1], int(sys.argv[2])
os.makedirs(f"{work}/subs", exist_ok=True)
j = 0
for k in range(procs):
    if not os.path.exists(f"{work}/sub{k}.json"):
        continue
    n = len(json.load(open(f"{work}/sub{k}.json"))["jobs"])
    found = {int(re.match(r"element-(\d+)\.png$", f).group(1)): f for f in os.listdir(f"{work}/sub{k}") if re.match(r"element-(\d+)\.png$", f)}
    for i in range(n):
        os.rename(f"{work}/sub{k}/{found[i]}", f"{work}/subs/{j:06d}.png")
        j += 1
print(f"  gathered {j} sub-frames")
PY2
    for try in 1 2 3; do
      bad=$(python3 scripts/v5-faults.py subs "$work/frames" "$work/subs" "$work/jobs.json" "$f0" | tr '\n' ' ')
      [[ -z "${bad// /}" ]] && break
      rm -rf "$work/again"; mkdir -p "$work/again"
      python3 -c "import json,sys; J=json.load(open('$work/jobs.json')); json.dump({'$key':'$slice','jobs':[J[int(i)] for i in sys.argv[1:]]}, open('$work/again.json','w'))" $bad
      nj=$(echo $bad | wc -w | tr -d ' ')
      npx remotion render ${V5_BROWSER:+--browser-executable="$V5_BROWSER"} "$bundle" "$sub" "$work/again" --sequence --image-format=png --frames="0-$((nj - 1))" --concurrency=1 --gl="$gl" --chromium-flags="$flags" \
        --timeout=240000 --scale="$scale" --props="$work/again.json" --log=error >>"$base.logs/again.log" 2>&1
      python3 - "$work" $bad <<'PY2'
import filecmp, os, re, sys
work, bad = sys.argv[1], [int(i) for i in sys.argv[2:]]
found = {int(re.match(r"element-(\d+)\.png$", f).group(1)): f for f in os.listdir(f"{work}/again") if f.startswith("element-")}
new = 0
for k, j in enumerate(bad):
    a, b = f"{work}/again/{found[k]}", f"{work}/subs/{j:06d}.png"
    if not filecmp.cmp(a, b, shallow=False):
        new += 1
        os.replace(a, b)
print(f"  {len(bad)} suspicious sub-frames drawn again, {new} came out different")
open(f"{work}/again.count", "w").write(str(new))
PY2
      [[ "$(cat "$work/again.count")" == 0 ]] && break
    done
  fi
  t_sub1=$(date +%s)
  python3 scripts/v5-average.py "$work/frames" "$work/subs" "$work/jobs.json" "$work/counts.txt" "$work/avg" "$f0"
  frames="$work/avg"
  t_avg=$(date +%s)
  echo "  sub-frames: $njobs in $((t_sub1 - t_sub0)) s ($(python3 -c "print(round(($t_sub1 - $t_sub0) * $procs / max($njobs, 1), 2))") s each per process); average $((t_avg - t_sub1)) s ($(python3 -c "print(round(($t_avg - $t_sub1) / $count, 3))") s per frame)"
  cp "$work/counts.txt" "$base.counts.txt"
fi

t_enc0=$(date +%s)
# 4. The delivery encode: BT.709, limited range, error-diffusion dither from 8-bit RGB to 4:2:0 so
#    the light backdrop does not band; high-quality x264.
audio_args=()
if [[ -n "$audio" ]]; then
  ss=$(python3 -c "print($f0 / $FPS)")
  dur=$(python3 -c "print($count / $FPS)")
  audio_args=(-ss "$ss" -t "$dur" -i "$audio" -map 0:v -map 1:a -c:a aac -b:a 320k -shortest)
fi
if [[ "${V5_ENCODE:-1}" == 1 ]]; then
ffmpeg -y -loglevel error -framerate $FPS -i "$frames/%06d.png" ${audio_args[@]+"${audio_args[@]}"} \
  -vf "scale=out_color_matrix=bt709:out_range=tv:flags=accurate_rnd+full_chroma_int+full_chroma_inp:sws_dither=ed,format=yuv420p" \
  -c:v libx264 -preset slow -crf "$crf" -tune film -x264-params "aq-mode=3:deblock=-1,-1:colorprim=bt709:transfer=bt709:colormatrix=bt709:range=tv" \
  -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv \
  -movflags +faststart "$out"
fi
t_encode=$(date +%s)

if (( keep )); then
  rm -rf "$base.frames"
  mv "$frames" "$base.frames"
fi
rm -rf "$work"
find "$(dirname "$out")" -name '._*' -delete 2>/dev/null || true

secs=$((t_render - t_bundle))
echo "$comp: bundle $((t_bundle - t_start)) s, render $secs s ($(python3 -c "print(round($count / max($secs, 1), 2))") frames/s, $(python3 -c "print(round($secs * $procs / $count, 2))") s per frame per process), encode $((t_encode - t_enc0)) s, total $((t_encode - t_start)) s; other render processes at the end: $(pgrep -f 'remotion render' | wc -l | tr -d ' ')"
[[ "${V5_ENCODE:-1}" == 1 ]] && ls -lh "$out" || true
