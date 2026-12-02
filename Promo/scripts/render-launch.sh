#!/usr/bin/env bash
# Renders the launch cut (composition `launch`: 1920×1080, 60 fps, about 69 s, with music and sound
# effects) into out/:
#   launch-master.mp4    high-quality master
#   launch.mp4           H.264 + AAC for sharing
#   launch-sfx-only.mp4  the same picture with the effects and no music, for judging them alone
#   launch-poster.png    a still of the tidy desktop
#
# It never touches Website/media. The landing page's files are cut from the 4K render instead:
# scripts/render-launch-4k.sh, then scripts/render-page-media.sh. Needs ffmpeg (brew install ffmpeg).
set -euo pipefail

cd "$(dirname "$0")/.."
[[ -e node_modules ]] || scripts/setup.sh
[[ -s public/music/funkee-monkeee-mixkit-1140.mp3 ]] || scripts/fetch-music.sh
[[ -s public/sfx/clickDown.wav ]] || node scripts/make-sfx.mjs

out="out"
mkdir -p "$out"

npx remotion render launch "$out/launch-master.mp4" --codec=h264 --crf=12 --audio-codec=aac --audio-bitrate=192k --log=error
ffmpeg -y -loglevel error -i "$out/launch-master.mp4" -c:v libx264 -preset slow -crf 21 -pix_fmt yuv420p -c:a aac -b:a 160k -movflags +faststart "$out/launch.mp4"
# The effects alone: an audio-only pass, put under the finished picture.
npx remotion render launch "$out/launch-sfx-only.wav" --codec=wav --props='{"audio":"sfx"}' --log=error
ffmpeg -y -loglevel error -i "$out/launch.mp4" -i "$out/launch-sfx-only.wav" -map 0:v -map 1:a -c:v copy -c:a aac -b:a 192k -shortest -movflags +faststart "$out/launch-sfx-only.mp4"
rm -f "$out/launch-sfx-only.wav"
npx remotion still launch "$out/launch-poster.png" --frame=392 --log=error  # "This is Multisway." over the two stacks

find "$out" -name '._*' -delete 2>/dev/null || true
ls -lh "$out"/launch*
