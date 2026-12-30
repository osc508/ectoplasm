#!/bin/zsh
# Makes the Mac download of Ectoplasm. It's signed with a Developer ID and
# notarised by Apple, so that it opens on any Mac. It ends up in
# macos/build/download. Our fork of fzf has releases of its own, which are made
# with the scripts in github.com/osc508/homebrew-tap.
#
# Usage: macos/release.sh [--test | --publish]
#   --test     sign for this Mac only, and don't send anything to Apple
#   --publish  afterwards, put it on GitHub, where the Release workflow adds the
#              Windows and Linux downloads and publishes them together
#
# Without --publish nothing is published. Signing opens a password prompt on
# the Mac, so run this where somebody can answer it.
#
# IDENTITY and PROFILE are the signing identity and the notarytool profile.
# TAP is a checkout of github.com/osc508/homebrew-tap. CHECK is the command that
# opens the app to see that it runs, if macos/check-app.sh has to be wrapped.
# BUILT is an app that macos/ectoplasm.sh made before, such as the one that was
# tested. It's signed instead of a new build, if no code has changed since.
set -eu
cd "${0:a:h}/.."

mode=${1:-}
[[ -z $mode || $mode == --test || $mode == --publish ]] || { echo "unknown option: $mode" >&2; exit 2; }
identity=${IDENTITY:-"Developer ID Application: Henry Catalini Smith (VN3Q2R77A3)"}
profile=${PROFILE:-box-notary}
repo=osc508/ectoplasm
out="$PWD/macos/build/download"
app="$out/Ectoplasm.app"

# What's signed has to be committed, and what's published has to be pushed too.
if [[ $mode != --test ]]; then
  [[ -z $(git status --porcelain) ]] || { echo "there are changes that aren't committed" >&2; exit 1; }
  [[ $mode != --publish || -n $(git branch -r --contains HEAD) ]] || { echo "there are commits that aren't pushed" >&2; exit 1; }
fi

date=$(date +%Y.%-m.%-d)
tag="v$date"
n=1
while [[ $mode != --test && -n $(git ls-remote --tags origin "refs/tags/$tag") ]]; do
  tag="v$date.$n"; n=$((n + 1))
done
echo "Making $tag"

if [[ -n ${BUILT:-} ]]; then
  built=${BUILT:a}
  [[ $built != "$out"/* ]] || { echo "$out is emptied first, so BUILT has to be somewhere else" >&2; exit 1; }
  info() { /usr/libexec/PlistBuddy -c "Print :$1" "$built/Contents/Info.plist"; }
  [[ $(info CFBundleShortVersionString) == "${tag#v}" ]] || { echo "$built isn't ${tag#v}" >&2; exit 1; }
  git diff --quiet "$(info GhosttyCommit)" HEAD -- . ':!*.md' ':!macos/release.sh' ':!macos/check-app.sh' ||
    { echo "the code has changed since $built was made" >&2; exit 1; }
else
  APP_VERSION=${tag#v} macos/ectoplasm.sh
  built=macos/build/Ectoplasm.app
fi
rm -rf "$out"
mkdir -p "$out"
cp -cR "$built" "$app"

if [[ $mode == --test ]]; then
  sign=(codesign --force --options runtime --sign -)
else
  sign=(codesign --force --options runtime --timestamp --sign "$identity")
fi
# Everything inside is signed before what holds it. Xcode's own entitlements
# let a debugger attach, which Apple refuses to notarise.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
$sign "$sparkle/Versions/B/XPCServices/Installer.xpc"
$sign --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
$sign "$sparkle/Versions/B/Autoupdate"
$sign "$sparkle/Versions/B/Updater.app"
$sign "$sparkle"
$sign "$app/Contents/PlugIns/DockTilePlugin.plugin"
entitlements=macos/Ghostty.entitlements
# Without a team, macOS only loads the framework if this check is off.
[[ $mode == --test ]] && entitlements=macos/GhosttyReleaseLocal.entitlements
$sign --entitlements "$entitlements" "$app"
codesign --verify --deep --strict "$app"

pack() {
  rm -f "$out/Ectoplasm-macos.zip"
  ditto -c -k --keepParent "$app" "$out/Ectoplasm-macos.zip"
}
pack
if [[ $mode != --test ]]; then
  xcrun notarytool submit "$out/Ectoplasm-macos.zip" --keychain-profile "$profile" --wait | tee "$out/Ectoplasm-macos.log"
  grep -q "status: Accepted" "$out/Ectoplasm-macos.log"
  # The app carries Apple's answer, so it opens without a connection too.
  xcrun stapler staple "$app"
  spctl --assess --type execute -vv "$app"
  pack
fi
# A signature can be valid on an app that crashes when it's opened, so nothing
# goes further before this has been seen to run. A window opens for ten seconds.
${CHECK:-macos/check-app.sh} "$app"
(cd "$out" && shasum -a 256 *.zip > SHA256SUMS.txt && cat SHA256SUMS.txt)
echo "Made $out"
[[ $mode == --publish ]] || exit 0

# It stays a draft until the Release workflow has added the Windows and Linux
# downloads. The website links to the files of the latest release, so that one
# needs the files for every system.
version=${tag#v}
awk -v heading="## $tag " 'index($0, heading) == 1 { on = 1; next } /^#+ / && on { exit } on' CHANGELOG.md > "$out/notes.md"
grep -q '[^[:space:]]' "$out/notes.md" || { echo "CHANGELOG.md has nothing about $tag" >&2; exit 1; }
printf '\nHow to install and use it: https://osc508.github.io/downloads/ectoplasm/\n' >> "$out/notes.md"
gh release create "$tag" "$out/Ectoplasm-macos.zip" --draft \
  --repo "$repo" --target "$(git rev-parse HEAD)" --title "Ectoplasm $version" --notes-file "$out/notes.md"
gh workflow run release.yml --repo "$repo" --ref main -f version="$version" -f publish=true

# Homebrew installs from this tap, so its cask needs the new version too.
tap=${TAP:-../homebrew-tap}
sum=$(shasum -a 256 "$out/Ectoplasm-macos.zip" | cut -d' ' -f1)
sed -i '' -e "s/^  version \".*\"/  version \"${tag#v}\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sum\"/" "$tap/Casks/ectoplasm.rb"
echo "When the workflow is done, run scripts/ectoplasm.sh $version in $tap, then commit and push it"
