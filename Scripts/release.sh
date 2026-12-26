#!/bin/zsh
# Make a release on this Mac, up to the finished files. Publishes nothing: that is Scripts/publish.sh.
#
#   Scripts/release.sh 1.0.0 notes.md          the newest commit on main, signed, and checked by Apple
#   Scripts/release.sh --try 1.0.0 notes.md    a rehearsal with the files as they are: nothing is sent to Apple, and
#                                              throwaway signatures take the place of the real ones
#
# notes.md is what people read before they update. The files end up in .build/releases/1.0.0.
#
# The login keychain has to hold three things, and macOS may ask before each is used: the certificate "Developer ID
# Application", Sparkle's private key, and the access to Apple's check, saved with
# "xcrun notarytool store-credentials notarization".
set -euo pipefail

script="${0:A}"
project="${script:h:h}"
try=0
if [[ "${1:-}" == --try ]]; then try=1; shift; fi
[[ $# == 2 && "$1" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && -s "$2" ]] || { sed -n '2,8p' "$script" >&2; exit 2; }
version="$1"
notes="${2:A}"
out="$project/.build/releases/$version"
if (( try )); then out+="-try"; fi

step() { print -r -- "$(date '+%H:%M')  $*"; }
stop() { print -r -- "Stopped: $*" >&2; exit 1; }
setting() { sed -n "s/^$1 = //p" "$source/Config/Distribution.xcconfig"; }

[[ ! -e "$out" ]] || stop "$out is already there. Move it away first."
cd "$project"
early=1   # nothing worth keeping yet
trap 'if (( $? )); then print -r -- "No release was made." >&2; (( ! early )) || rm -rf "$out"; fi' EXIT
trap 'exit 130' INT TERM HUP

# ---- What is released
#
# A copy of the files, so nothing else in this folder gets into the app: no unsaved work, no Config/Local.xcconfig.
source="$out/source"
export COPYFILE_DISABLE=1   # no "._" files from an external drive
if (( try )); then
  commit="$(git rev-parse HEAD), with the files as they are"
  build=$(git rev-list --count HEAD)
  mkdir -p "$source"
  git ls-files -z --cached --others --exclude-standard | while IFS= read -r -d '' file; do
    [[ ! -f "$file" ]] || { mkdir -p "$source/${file:h}"; cp "$file" "$source/$file"; }
  done
else
  git fetch --quiet origin main
  commit=$(git rev-parse HEAD)
  [[ "$commit" == "$(git rev-parse origin/main)" ]] || stop "check out main, exactly as it is on GitHub."
  git diff --quiet HEAD || stop "there are changes that aren't committed. They would be missing in the release."
  [[ -z "$(git ls-remote --tags origin "refs/tags/v$version")" ]] || stop "version $version is already published."
  build=$(git rev-list --count HEAD)
  mkdir -p "$source"
  git archive HEAD | tar -x -C "$source"
fi
step "Multisway $version ($build) from $commit"
[[ "$(setting MARKETING_VERSION)" == "$version" ]] || stop "Config/Distribution.xcconfig says $(setting MARKETING_VERSION). Change it there first."

# ---- What is online now
key=$(setting SPARKLE_PUBLIC_ED_KEY)
feed=$(sed 's|\$()||' <<<"$(setting UPDATE_FEED_YES)")
online=none
answer=$(curl --silent --show-error --location --output "$out/online.xml" --write-out '%{http_code}' "$feed")
case "$answer" in
  200)
    online="$out/online.xml"
    xcrun swift "$source/Scripts/check-appcast.swift" "$online" "$key" || stop "the appcast online isn't ours."
    newest=$(grep -o '<sparkle:version>[0-9]*' "$online" | grep -o '[0-9]*$' | sort -n | tail -1)
    (( build > newest )) || stop "build $build isn't higher than $newest, which is online. Sparkle would ignore it."
    step "Online now: build $newest" ;;
  404) rm -f "$out/online.xml"; step "Nothing is online yet at $feed, so this is the first release" ;;
  *) stop "$feed answered $answer" ;;
esac

# ---- Keys, before the long part
packages="$project/.build/spm"
bin="$packages/artifacts/sparkle/Sparkle/bin"
xcodebuild -resolvePackageDependencies -project "$source/Multisway.xcodeproj" -scheme Multisway \
  -clonedSourcePackagesDirPath "$packages" -onlyUsePackageVersionsFromResolvedFile -quiet >/dev/null
if (( try )); then
  # A throwaway key for the feed.
  pair=$(xcrun swift - <<'SWIFT'
import CryptoKit
let key = Curve25519.Signing.PrivateKey()
print(key.rawRepresentation.base64EncodedString(), key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
  )
  key="${pair#* }"
  export ED_KEY_FILE="$out/throwaway-key.txt"
  print -r -- "${pair% *}" > "$ED_KEY_FILE"
  signing=(CODE_SIGN_IDENTITY=-)
else
  # A line for each certificate: its hash and its name, which ends with the team in brackets.
  identity=$(security find-identity -v -p codesigning | sed -n 's/.* \([0-9A-F]\{40\}\) "\(Developer ID Application: .*\)"/\1 \2/p' | sort -u)
  [[ -n "$identity" && "$identity" != *$'\n'* ]] || stop "exactly one Developer ID Application certificate is needed in the keychain."
  team="${${identity##*\(}%\)}"
  identity="${identity%% *}"
  [[ "$("$bin/generate_keys" -p)" == "$key" ]] || stop "the Sparkle key in the keychain isn't the one in Config/Distribution.xcconfig."
  apple=(--keychain-profile "${NOTARY_PROFILE:-notarization}")
  xcrun notarytool history "${apple[@]}" >/dev/null || stop "no access to Apple's check."
  signing=(DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Developer ID Application" OTHER_CODE_SIGN_FLAGS=--timestamp)
fi

# ---- Checks and build
early=0
step "Core checks"
xcrun swiftc -swift-version 6 "$source"/Multisway/Core/*.swift "$source/Tests/CoreChecks.swift" -o "$out/core-checks"
"$out/core-checks"
rm "$out/core-checks"

step "Build"
xcodebuild -project "$source/Multisway.xcodeproj" -scheme Multisway -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$out/derived" -archivePath "$out/Multisway.xcarchive" \
  -clonedSourcePackagesDirPath "$packages" -onlyUsePackageVersionsFromResolvedFile \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" UPDATES=YES SPARKLE_PUBLIC_ED_KEY="$key" \
  "${signing[@]}" archive -quiet > "$out/build.log" 2>&1 || { tail -20 "$out/build.log" >&2; stop "the build failed, see $out/build.log"; }
if (( try )); then
  ditto "$out/Multisway.xcarchive/Products/Applications/Multisway.app" "$out/app/Multisway.app"
else
  # Signs the app and Sparkle's helpers inside it once more, all with Developer ID.
  cat > "$out/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>teamID</key><string>$team</string>
</dict></plist>
PLIST
  xcodebuild -exportArchive -archivePath "$out/Multisway.xcarchive" -exportOptionsPlist "$out/export.plist" \
    -exportPath "$out/app" >> "$out/build.log" 2>&1 || { tail -20 "$out/build.log" >&2; stop "signing failed, see $out/build.log"; }
fi
app="$out/app/Multisway.app"

# ---- Is it what it should be?
step "Check the app"
info() { plutil -extract "$1" raw "$app/Contents/Info.plist"; }
same() { [[ "$2" == "$3" ]] || stop "$1 is $2, not $3"; }
same "the version" "$(info CFBundleShortVersionString)" "$version"
same "the build number" "$(info CFBundleVersion)" "$build"
same "the update address" "$(info SUFeedURL)" "$feed"
same "the update key" "$(info SUPublicEDKey)" "$key"
same "the oldest macOS" "$(info LSMinimumSystemVersion)" 14.0
same "the list of processors" "$(lipo -archs "$app/Contents/MacOS/Multisway")" "x86_64 arm64"
tail -n "$(wc -l < "$packages/artifacts/sparkle/Sparkle/LICENSE" | tr -d ' ')" "$app/Contents/Resources/Licenses.txt" \
  | cmp -s - "$packages/artifacts/sparkle/Sparkle/LICENSE" || stop "Multisway/Licenses.txt doesn't end with the license of this Sparkle version."
! grep -rqF -e "$HOME" -e "$project" "$app" || stop "the app has a path of this Mac in it."
codesign --verify --deep --strict "$app"
if (( ! try )); then
  find "$app" -type f -perm +111 | while IFS= read -r file; do
    [[ "$(file -b "$file")" == *Mach-O* ]] || continue
    sign=$(codesign -dv "$file" 2>&1)
    [[ "$sign" == *"TeamIdentifier=$team"* && "$sign" == *runtime* && "$sign" == *Timestamp=* ]] || stop "${file#$app/} isn't signed as Apple wants it."
  done
  [[ -z "$(codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -o '<key>[^<]*')" ]] || stop "the app has special rights. It should have none."
fi

# ---- Apple's check. Its ticket goes into the file, so the first start works without internet.
approve() { # <what is sent> <what gets the ticket>
  step "Apple checks ${2:t} (minutes, sometimes much longer)"
  local answer="$out/apple-${2:t}.json"
  xcrun notarytool submit "$1" "${apple[@]}" --wait --output-format json > "$answer" || true
  local id=$(plutil -extract id raw "$answer" 2>/dev/null)
  [[ -n "$id" ]] || stop "Apple didn't answer. See the lines above."
  xcrun notarytool log "$id" "${apple[@]}" "${answer%.json}-log.json" >/dev/null || true
  [[ "$(plutil -extract status raw "$answer")" == Accepted ]] || stop "Apple didn't accept ${2:t}. The reasons are in ${answer%.json}-log.json."
  xcrun stapler staple "$2" && xcrun stapler validate "$2" || stop "Apple's ticket couldn't be attached to ${2:t}."
}
if (( try )); then
  step "Skipped: Apple's check"
else
  ditto -c -k --keepParent "$app" "$out/app.zip"
  approve "$out/app.zip" "$app"
  rm "$out/app.zip"
  spctl --assess --type execute "$app" || stop "macOS wouldn't open the app."
fi

step "Disk image"
image="$out/Multisway.dmg"
zsh "$source/Scripts/make-dmg.sh" "$app" "$image"
if (( try )); then
  codesign --sign - "$image"
else
  codesign --sign "$identity" --timestamp "$image"
  approve "$image" "$image"
  spctl --assess --type open --context context:primary-signature "$image" || stop "macOS wouldn't open the image."
fi

step "Appcast"
SPARKLE_BIN="$bin" zsh "$source/Scripts/make-appcast.sh" "$image" "$notes" "$online" "$out/appcast.xml"

# ---- Done. Kept: the archive, whose debug symbols make crash reports readable, and Apple's answers.
cp "$notes" "$out/notes.md"
rm -rf "$out/derived" "$out/source" "$out/export.plist" "$out/throwaway-key.txt"
sum=$(shasum -a 256 "$image" | cut -d' ' -f1)
if (( try )); then
  step "The rehearsal went through. These files are not for publishing: $out"
else
  # Scripts/publish.sh publishes only what has this file.
  printf '%s\n' "version=$version" "build=$build" "commit=$commit" "sha256=$sum" > "$out/ready.txt"
  step "Ready: $out/Multisway.dmg and appcast.xml. Nothing is published yet."
  print -r -- "       To publish: Scripts/publish.sh $version path/to/website-checkout"
fi
