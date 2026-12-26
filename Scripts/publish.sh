#!/bin/zsh
# Publish a release that Scripts/release.sh has made. Asks before each of its two steps. After a stop, run it again: it
# goes on where it was.
#
#   Scripts/publish.sh 1.0.0 path/to/website-checkout
#
# 1. GitHub: the release v1.0.0 with Multisway.dmg. GitHub sets the tag on the commit the app was built from.
# 2. multisway.com: appcast.xml, which offers the new version to every copy of Multisway. It comes last, when the
#    download works. website-checkout is a checkout of feature/marketing-assets, which the website is published from.
set -euo pipefail

script="${0:A}"
[[ $# == 2 && -d "$2/Website" ]] || { sed -n '2,9p' "$script" >&2; exit 2; }
version="$1"
site="${2:A}"
files="${script:h:h}/.build/releases/$version"
repository="StewardMelvinTang/Multisway"
download="https://github.com/$repository/releases/download/v$version/Multisway.dmg"
feed="https://multisway.com/appcast.xml"
branch="feature/marketing-assets"

stop() { print -r -- "Stopped: $*" >&2; exit 1; }
ask() { # only a person at the keyboard can answer
  [[ -t 0 ]] || stop "this needs an answer from the keyboard."
  local answer
  print -rn -- "$1 Type $version to go on: "
  read -r answer || true
  [[ "$answer" == "$version" ]] || stop "nothing more was published."
}
delivers() { # <address> <file>: whether the address delivers exactly this file
  local copy=$(mktemp) result=1
  if curl --silent --fail --location --output "$copy" "$1" && cmp -s "$copy" "$2"; then result=0; fi
  rm -f "$copy"
  return $result
}
wait_for() {
  for _ in {1..60}; do
    if delivers "$1" "$2"; then return; fi
    sleep 10
  done
  stop "$1 doesn't deliver ${2:t} after 10 minutes."
}

same_feed() { # the appcast online has to be the one this release was made from, or already the new one
  local now=$(mktemp) code
  code=$(curl --silent --location --output "$now" --write-out '%{http_code}' "$feed") || true
  case "$code" in
    200) cmp -s "$now" "$files/appcast.xml" || { [[ -f "$files/online.xml" ]] && cmp -s "$now" "$files/online.xml"; } \
           || stop "the appcast online has changed since this release was made. Make one with a new version number." ;;
    404) [[ ! -f "$files/online.xml" ]] || stop "the appcast that was online is gone." ;;
    *) stop "$feed answered $code. Try again later." ;;
  esac
  rm -f "$now"
}

# ---- Everything that could go wrong later, before the first step
command -v gh >/dev/null || stop "GitHub's command line tool gh is missing."
[[ -f "$files/ready.txt" ]] || stop "$files has no finished release. Rehearsals can't be published."
value() { sed -n "s/^$1=//p" "$files/ready.txt"; }
[[ "$(shasum -a 256 "$files/Multisway.dmg" | cut -d' ' -f1)" == "$(value sha256)" ]] || stop "Multisway.dmg was changed after the release was made."
xcrun stapler validate "$files/Multisway.dmg" >/dev/null || stop "Apple's ticket on Multisway.dmg couldn't be confirmed. This needs the internet."
[[ "$(git -C "$site" config user.email)" == *@users.noreply.github.com ]] || stop "set a noreply address as user.email in $site. The commit is public."
[[ -z "$(git -C "$site" status --porcelain -- Website ':!Website/appcast.xml')" ]] || stop "$site has changes in Website that aren't committed."
git -C "$site" fetch --quiet origin "$branch"
git -C "$site" merge-base --is-ancestor FETCH_HEAD HEAD || stop "$site isn't up to date with $branch on GitHub."
[[ -z "$(git -C "$site" log --oneline FETCH_HEAD..HEAD -- . ':!Website/appcast.xml')" ]] \
  || stop "$site has commits that aren't on GitHub yet. They would go online too."
grep -q 'appcast.xml' "$site/Website/build.sh" \
  || stop "the website doesn't publish appcast.xml yet. Add this line to Website/build.sh: [ ! -f appcast.xml ] || cp appcast.xml dist/"
same_feed

print -r -- "Multisway $version (build $(value build)), commit $(value commit)"
print -r -- "Release notes:"
sed 's/^/  | /' "$files/notes.md"
print

if delivers "$download" "$files/Multisway.dmg"; then
  print -r -- "Step 1 of 2 is done already: $download"
else
  ask "Step 1 of 2: publish it on GitHub, for everyone."
  gh release create "v$version" "$files/Multisway.dmg" --repo "$repository" --target "$(value commit)" \
    --title "Multisway $version" --notes-file "$files/notes.md"
  print -r -- "Checking the download…"
  wait_for "$download" "$files/Multisway.dmg"
  print -r -- "The download works: $download"
fi

if delivers "$feed" "$files/appcast.xml"; then
  print -r -- "Step 2 of 2 is done already: $feed"
else
  same_feed
  ask "Step 2 of 2: offer it to every copy of Multisway, on multisway.com."
  cp "$files/appcast.xml" "$site/Website/appcast.xml"
  git -C "$site" add Website/appcast.xml
  git -C "$site" diff --cached --quiet -- Website/appcast.xml \
    || git -C "$site" commit --quiet --message "Appcast: Multisway $version" -- Website/appcast.xml
  git -C "$site" push --quiet origin "HEAD:$branch"
  print -r -- "Waiting for the website…"
  wait_for "$feed" "$files/appcast.xml"
fi
print -r -- "Multisway $version is published."
