#!/usr/bin/env bash
# Downloads the promo's music into public/music/. The file isn't kept in Git: the Mixkit User Terms
# don't allow making an Item available to others on its own, only inside a finished work.
#
#   Track:   "Funkee Monkeee" by Michael Ramir C.
#   Source:  https://mixkit.co/free-stock-music/funk/  (asset https://assets.mixkit.co/music/1140/1140.mp3)
#   Licence: Mixkit Stock Music Free License, https://mixkit.co/license/#musicFree
#            Allowed: web and social video, online ads, YouTube. Not allowed: TV or radio broadcast,
#            CDs/DVDs, video games, remixing it into a music-only track, registering it with a
#            rights-management service.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p public/music
out="public/music/funkee-monkeee-mixkit-1140.mp3"
if [[ -s "$out" ]]; then echo "$out already present"; exit 0; fi
curl -fsSL -o "$out" "https://assets.mixkit.co/music/1140/1140.mp3"
find public -name '._*' -delete 2>/dev/null || true
echo "Downloaded $out"
