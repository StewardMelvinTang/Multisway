#!/usr/bin/env bash
# Renders `launch-real` (the launch cut with the realistic macOS interface, src/launch/LaunchReal.tsx)
# the same way render-launch.sh renders `launch`: 1920×1080, 60 fps, music and effects. Output goes
# to a folder outside the repo ($MULTISWAY_LOCAL), never into it or Website/media.
#   launch-real-master.mp4   high-quality master (CRF 12)
#   launch-real.mp4          H.264 + AAC for sharing (CRF 21, fast start)
#   launch-real-poster.png   "This is Multisway." over the two stacks (frame 392, as the launch cut's)
set -euo pipefail
cd "$(dirname "$0")/.."
out="${MULTISWAY_LOCAL:?set MULTISWAY_LOCAL to the folder for local renders}/launch-real"
mkdir -p "$out"
npx remotion render src/index.ts launch-real "$out/launch-real-master.mp4" --codec=h264 --crf=12 --audio-codec=aac --audio-bitrate=192k --concurrency="${CONCURRENCY:-8}" --log=error
ffmpeg -y -loglevel error -i "$out/launch-real-master.mp4" -c:v libx264 -preset slow -crf 21 -pix_fmt yuv420p -c:a aac -b:a 160k -movflags +faststart "$out/launch-real.mp4"
npx remotion still src/index.ts launch-real "$out/launch-real-poster.png" --frame=392 --log=error
find "$out" -name '._*' -delete 2>/dev/null || true
ls -lh "$out"/launch-real*
