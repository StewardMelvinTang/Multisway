#!/bin/zsh
# Add a new version to the appcast, the file that tells every copy of Multisway about updates.
#
#   Scripts/make-appcast.sh <Multisway.dmg> <release-notes.md> <old appcast.xml> <new appcast.xml>
#
# The old one is what is online now, or "none" for the very first release. Version, build number and key are read from
# the app in the image. Older versions keep their addresses.
#
# Sparkle's private key comes from the login keychain (macOS may ask). ED_KEY_FILE takes it from a file, for tests.
set -euo pipefail

stop() { echo "$1" >&2; exit 1; }
script="${0:A}"
[[ $# == 4 && -f "$1" && -s "$2" && ( -f "$3" || "$3" == none ) ]] || { sed -n '2,4p' "$script" >&2; exit 2; }
image="${1:A}"; notes="${2:A}"; old="$3"; new="${4:A}"
[[ "$old" == none ]] || old="${old:A}"
releases="https://github.com/StewardMelvinTang/Multisway/releases/download"
tools="${SPARKLE_BIN:-${script:h:h}/.build/spm/artifacts/sparkle/Sparkle/bin}"
[[ -x "$tools/generate_appcast" ]] || stop "Sparkle's tools aren't in $tools. Build the app once, or set SPARKLE_BIN."

work=$(mktemp -d "${TMPDIR:-/tmp}/multisway-appcast.XXXXXX")
folder=""
finish() {
  [[ -z "$folder" ]] || hdiutil detach "$folder" -quiet -force >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap finish EXIT INT TERM

# -noverify: hdiutil would first list the parts it checks, which look like the line with the folder.
folder=$(hdiutil attach -readonly -noverify -nobrowse -noautoopen "$image" 2>/dev/null | awk -F'\t' '/Apple_HFS/ {print $NF}') || true
[[ -d "$folder" ]] || stop "$image couldn't be opened."
info="$folder/Multisway.app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
key=$(plutil -extract SUPublicEDKey raw "$info")
hdiutil detach "$folder" -quiet || hdiutil detach "$folder" -quiet -force || stop "$folder couldn't be ejected."
folder=""

# Sparkle's tool gives every image it finds the same address and rewrites the older entries. So it gets a folder with
# nothing but the new image: entries without an image in the folder stay as they are.
mkdir "$work/feed"
cp "$image" "$work/feed/Multisway.dmg"
cp "$notes" "$work/feed/Multisway.md"
[[ "$old" == none ]] || cp "$old" "$work/feed/appcast.xml"
# It keeps an unpacked copy of every version. Nobody needs that afterwards.
cache="$HOME/Library/Caches/Sparkle_generate_appcast"
[[ ! -e "$cache" ]] || cache=""
private=()
[[ -z "${ED_KEY_FILE:-}" ]] || private=(--ed-key-file "$ED_KEY_FILE")
"$tools/generate_appcast" "${private[@]}" --download-url-prefix "$releases/v$version/" \
  --link https://multisway.com --embed-release-notes --maximum-deltas 0 "$work/feed" \
  || stop "Sparkle's tool couldn't write the appcast."
[[ -z "$cache" ]] || rm -rf "$cache"

check=("$work/feed/appcast.xml" "$key" "$image" "$version" "$build" "$releases/v$version/Multisway.dmg")
[[ "$old" == none ]] || check+=("$old")
xcrun swift "${script:h}/check-appcast.swift" "${check[@]}"
cp "$work/feed/appcast.xml" "$new"
echo "Wrote $new"
