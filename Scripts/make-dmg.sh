#!/bin/zsh
# Put a built Multisway.app into a disk image with the "Drag Multisway into Applications" window.
#
#   Scripts/make-dmg.sh path/to/Multisway.app path/to/Multisway.dmg
#
# The app is copied as it is, with its signature. The window comes from Scripts/dmg (see README.md there).
# Signs nothing. Needs only what macOS and Xcode bring along.
set -euo pipefail

stop() { echo "$1" >&2; exit 1; }
parts="${0:A:h}/dmg"
[[ $# == 2 && -f "$1/Contents/Info.plist" && "$2" == *.dmg ]] || { sed -n '2,4p' "${0:A}" >&2; exit 2; }
app="${1:A}"
output="${2:A}"
# The window's layout finds its picture by the name of the volume, and the icon's place by the name of the app.
volume="Multisway"
[[ "${app:t}" == "Multisway.app" ]] || stop "The app must be called Multisway.app."

work=$(mktemp -d "${TMPDIR:-/tmp}/multisway-dmg.XXXXXX")
device=""
finish() {
  [[ -z "$device" ]] || hdiutil detach "$device" -quiet -force >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap finish EXIT INT TERM

contents="$work/contents"
mkdir -p "$contents/.background"
ditto "$app" "$contents/Multisway.app"
ln -s /Applications "$contents/Applications"
tiffutil -cathidpicheck "$parts/background.png" "$parts/background@2x.png" -out "$contents/.background/background.tiff" >/dev/null 2>&1 \
  || stop "The two pictures in $parts don't fit together."
cp "$parts/DS_Store" "$contents/.DS_Store"
cp "$app/Contents/Resources/AppIcon.icns" "$contents/.VolumeIcon.icns"
# Marks of this Mac, such as the quarantine flag, don't belong in a download.
xattr -cr "$contents"
find "$contents" -name '._*' -delete
[[ ! -d "$app/Contents/_CodeSignature" ]] || codesign --verify --deep --strict "$contents/Multisway.app"

# A writable image first: the volume gets its icon only while it is mounted. Finder doesn't show it meanwhile.
size=$(( $(du -sm "$contents" | cut -f1) + 20 ))
hdiutil create -quiet -volname "$volume" -srcfolder "$contents" -fs HFS+ -format UDRW -size "${size}m" "$work/writable.dmg" \
  || stop "The disk image couldn't be made. Is the disk full?"
mounted=$(hdiutil attach -readwrite -noverify -noautoopen -nobrowse "$work/writable.dmg" 2>/dev/null) || true
device=$(print -r -- "$mounted" | awk '/Apple_HFS/ {print $1}')
folder=$(print -r -- "$mounted" | awk -F'\t' '/Apple_HFS/ {print $NF}')
[[ -n "$device" && -d "$folder" ]] || stop "The new disk image couldn't be opened."
xcrun SetFile -a C "$folder"
rm -rf "$folder/.fseventsd" "$folder/.Trashes"
chmod -Rf go-w "$folder" 2>/dev/null || true
hdiutil detach "$device" -quiet || hdiutil detach "$device" -quiet -force
device=""

mkdir -p "${output:h}"
hdiutil convert -quiet "$work/writable.dmg" -format UDZO -imagekey zlib-level=9 -ov -o "$output" || stop "The disk image couldn't be written to $output. Is the disk full?"
hdiutil verify -quiet "$output" || stop "$output is damaged."
echo "Wrote $output ($(du -h "$output" | cut -f1 | tr -d ' '))"
