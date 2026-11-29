#!/bin/sh
# Collects the files that are published into dist/, for Cloudflare Pages.
#
# Pages settings: root directory "Website", build command "sh build.sh", output directory "dist".
# The notes, preview.py and functions/ stay out of dist/, so they are not served as pages.
# Pages picks up functions/ from this folder on its own.
set -eu
cd "$(dirname "$0")"
rm -rf dist
mkdir dist
cp index.html styles.css site.js dist/
cp -R assets media dist/
find dist -name '._*' -delete
find dist -name '.DS_Store' -delete
echo "Built dist/: $(find dist -type f | wc -l | tr -d ' ') files"
