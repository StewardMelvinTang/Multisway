#!/bin/zsh
# Build a Release copy of Multisway and install it in /Applications, without opening Xcode.
#
#   Scripts/install-local.sh            build, install and open
#   Scripts/install-local.sh --no-open  build and install only
#
# Sign with the local certificate (Config/Local.xcconfig, see README) so the installed app keeps its
# Accessibility permission across reinstalls. With ad hoc signing every install counts as a new app.
set -euo pipefail

project_dir="${0:A:h:h}"
derived="$HOME/Library/Developer/Xcode/DerivedData/Multisway-Local"
built="$derived/Build/Products/Release/Multisway.app"
target="/Applications/Multisway.app"
bundle_id="com.multisway.app"

echo "Building Release…"
xcodebuild -project "$project_dir/Multisway.xcodeproj" -scheme Multisway -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" build -quiet

requirement=$(codesign -d -r- "$built" 2>&1 | grep designated || true)
if [[ "$requirement" == *cdhash* ]]; then
  echo "Note: this build is signed ad hoc, so macOS will ask for Accessibility again after each install."
  echo "      See README, \"Keep Accessibility access across rebuilds\"."
fi

# Quit a running copy (installed or launched from Xcode) so the new one can take over.
if pgrep -qf "Multisway.app/Contents/MacOS/Multisway"; then
  echo "Quitting the running Multisway…"
  osascript -e "tell application id \"$bundle_id\" to quit" >/dev/null 2>&1 || true
  for _ in {1..20}; do pgrep -qf "Multisway.app/Contents/MacOS/Multisway" || break; sleep 0.25; done
fi

if [[ -d "$target" ]]; then
  existing=$(defaults read "$target/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
  if [[ "$existing" != "$bundle_id" ]]; then
    echo "$target exists but is not Multisway ($existing). Leaving it alone." >&2
    exit 1
  fi
  rm -rf "$target"
fi
ditto "$built" "$target"
codesign --verify --strict "$target"
echo "Installed $(defaults read "$target/Contents/Info" CFBundleShortVersionString) at $target"

[[ "${1:-}" == "--no-open" ]] || open "$target"
