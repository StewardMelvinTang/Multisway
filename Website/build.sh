#!/bin/sh
# Collects the files that are published into dist/, for Cloudflare.
#
# Cloudflare build settings: root directory "Website", build command "npm ci && sh build.sh",
# deploy command "npm run deploy", which runs the wrangler version pinned in package.json and
# package-lock.json (wrangler.jsonc publishes dist/ with worker.js in front).
# The notes, preview.py and the scripts stay out of dist/, so they are not served as pages.
set -eu
cd "$(dirname "$0")"
rm -rf dist
mkdir dist
cp index.html 404.html styles.css site.js sitemap.xml robots.txt llms.txt dist/
# The stylesheet goes out without its comments. They are almost a third of its download, and the page
# can't be drawn before it has arrived.
node -e 'const fs = require("fs"), f = "dist/styles.css"; fs.writeFileSync(f, fs.readFileSync(f, "utf8").replace(/\/\*[^]*?\*\//g, "").replace(/\n\s*\n/g, "\n"));'
# The IndexNow key: a file named after the key, holding the key, so Bing accepts URL pings.
cp 1cc1c523b110d85f87ec3a0aaa4068e5.txt dist/
cp -R assets media privacy dist/
# Google and older browsers look for the icon at the site root first.
cp assets/favicon.ico dist/favicon.ico
# What the app reads to find new versions. Scripts/publish.sh (on main) puts it here with each release.
[ ! -f appcast.xml ] || cp appcast.xml dist/
find dist -name '._*' -delete
find dist -name '.DS_Store' -delete
# Each video's size in bytes, for worker.js's range answers: Cloudflare's file serving hands the
# Worker a stream without a length. Bundled into the Worker by wrangler; not published as a file.
{
  printf '{'
  sep=''
  for f in dist/media/*; do
    printf '%s"/%s": %s' "$sep" "${f#dist/}" "$(wc -c < "$f" | tr -d ' ')"
    sep=', '
  done
  printf '}\n'
} > media-sizes.json
echo "Built dist/: $(find dist -type f | wc -l | tr -d ' ') files"
