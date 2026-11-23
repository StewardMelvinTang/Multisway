#!/usr/bin/env bash
# Installs Promo's dependencies on the Mac's internal drive and links them in.
#
# The repository lives on an exFAT SSD (128 KB clusters, AppleDouble files), where node_modules is
# slow and about 15 times larger, so it is kept on internal storage like DerivedData. npm replaces a
# symlinked node_modules when it runs in place, so the install runs in a mirror folder instead.
#
# Run it again after changing package.json. To add a package:
#   npm install --prefix "$PROMO_DEPS" --save-exact <package>   then   scripts/setup.sh --copy-back
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
deps="${PROMO_DEPS:-$HOME/Library/Caches/Multisway/promo}"

if [[ "${1:-}" == "--copy-back" ]]; then
  cp "$deps/package.json" "$deps/package-lock.json" "$here/"
  echo "Copied package.json and package-lock.json back to $here"
  exit 0
fi

mkdir -p "$deps"
cp "$here/package.json" "$here/package-lock.json" "$deps/"
(cd "$deps" && npm ci --no-audit --no-fund)

if [[ -e "$here/node_modules" && ! -L "$here/node_modules" ]]; then
  echo "Removing a node_modules folder that was installed on the SSD"
  rm -rf "$here/node_modules"
fi
ln -sfn "$deps/node_modules" "$here/node_modules"
echo "Dependencies installed in $deps/node_modules and linked from $here/node_modules"
