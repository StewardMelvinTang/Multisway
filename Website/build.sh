#!/bin/sh
# Collects the files that are published into dist/, for Cloudflare.
#
# Cloudflare build settings: root directory "Website", build command "sh build.sh", deploy
# command "npx wrangler deploy" (wrangler.jsonc publishes dist/ with worker.js in front).
# The notes, preview.py and the scripts stay out of dist/, so they are not served as pages.
set -eu
cd "$(dirname "$0")"
rm -rf dist
mkdir dist
cp index.html styles.css site.js sitemap.xml dist/
cp -R assets media privacy dist/
find dist -name '._*' -delete
find dist -name '.DS_Store' -delete
echo "Built dist/: $(find dist -type f | wc -l | tr -d ' ') files"
