#!/usr/bin/env bash
# Renders the launch cut at 3840×2160, 60 fps, with music and sound effects, into out/:
#   launch-4k-master.mp4   near-lossless master; scripts/render-page-media.sh cuts the page's
#                          trailer, feature clips and posters from it
#   launch-4k.mp4          H.264 + AAC for sharing and for uploading to a video host
#   launch-4k-poster.png   a still of the tidy desktop
# The composition is 1920×1080; --scale=2 draws every frame at twice that size. Everything in it is
# vector art, CSS or type, so this is a true 4K picture, not an upscale.
#
# Two settings matter at 4K on a 16 GB Mac:
#   - blur off: the motion-blur wrapper round the flip draws each frame ten times, which runs the
#     browser out of memory at this size and spoils a few frames before it does. It has no visible
#     effect in this film (see LaunchProps in src/launch/Launch.tsx), so nothing is lost.
#   - three frames at a time: the default of five was not tried without the wrapper; three is known
#     to fit.
# Needs ffmpeg with libx264 (brew install ffmpeg).
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh
[[ -s public/music/funkee-monkeee-mixkit-1140.mp3 ]] || scripts/fetch-music.sh
[[ -s public/sfx/clickDown.wav ]] || node scripts/make-sfx.mjs

out="out"
mkdir -p "$out"

npx remotion render launch "$out/launch-4k-master.mp4" --scale=2 --codec=h264 --crf=10 --audio-codec=aac --audio-bitrate=320k --concurrency=3 --props='{"blur":false}' --log=error
# The file to share: smaller, with the index at the front so it starts playing before it has loaded.
ffmpeg -y -loglevel error -i "$out/launch-4k-master.mp4" -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p -c:a aac -b:a 256k -movflags +faststart "$out/launch-4k.mp4"
npx remotion still launch "$out/launch-4k-poster.png" --frame=392 --scale=2 --props='{"blur":false}' --log=error  # "This is Multisway." over the two stacks

find "$out" -name '._*' -delete 2>/dev/null || true
ls -lh "$out"/launch-4k*
