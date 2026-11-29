#!/usr/bin/env bash
# Renders the launch cut at 3840×2160, 60 fps, with music and sound effects, into out/launch-4k.mp4.
# The composition is 1920×1080; --scale=2 draws every frame at twice that size. Everything in it is
# vector art, CSS or type, so this is a true 4K picture, not an upscale.
#
# Two settings matter at 4K on a 16 GB Mac:
#   - blur off: the motion-blur wrapper round the flip draws each frame ten times, which runs the
#     browser out of memory at this size and spoils a few frames before it does. It has no visible
#     effect in this film (see LaunchProps in src/launch/Launch.tsx), so nothing is lost.
#   - three frames at a time: the default of five was not tried without the wrapper; three is known
#     to fit.
# Expect about 35 minutes (an estimate: the delivered file was rendered in parts and joined; this
# one-pass command has not been run from start to finish). Needs ffmpeg (brew install ffmpeg).
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh
[[ -s public/music/funkee-monkeee-mixkit-1140.mp3 ]] || scripts/fetch-music.sh
[[ -s public/sfx/clickDown.wav ]] || node scripts/make-sfx.mjs

out="out"
mkdir -p "$out"

npx remotion render launch "$out/launch-4k-render.mp4" --scale=2 --codec=h264 --crf=16 --audio-codec=aac --audio-bitrate=256k --concurrency=3 --props='{"blur":false}' --log=error
# Same streams, with the index at the front so the file starts playing before it has fully loaded.
ffmpeg -y -loglevel error -i "$out/launch-4k-render.mp4" -c copy -movflags +faststart "$out/launch-4k.mp4"
rm -f "$out/launch-4k-render.mp4"

find "$out" -name '._*' -delete 2>/dev/null || true
ls -lh "$out/launch-4k.mp4"
