#!/bin/zsh
# Makes the Mac download of Ectoplasm. It's signed with a Developer ID and
# notarised by Apple, so that it opens on any Mac. It ends up in
# macos/build/download. Our fork of fzf has releases of its own, which are made
# with the scripts in github.com/osc508/homebrew-tap.
#
# Usage: macos/release.sh [--test | --publish]
#   --test     sign for this Mac only, and don't send anything to Apple
#   --publish  afterwards, put it on GitHub as a release
#
# Without --publish nothing is published. Signing opens a password prompt on
# the Mac, so run this where somebody can answer it.
#
# IDENTITY and PROFILE are the signing identity and the notarytool profile.
# TAP is a checkout of github.com/osc508/homebrew-tap.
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

APP_VERSION=${tag#v} macos/ectoplasm.sh
rm -rf "$out"
mkdir -p "$out"
cp -cR macos/build/Ectoplasm.app "$app"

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
(cd "$out" && shasum -a 256 *.zip > SHA256SUMS.txt && cat SHA256SUMS.txt)
echo "Made $out"
[[ $mode == --publish ]] || exit 0

cat > "$out/notes.md" <<NOTES
An experimental build for trying OSC 508 with your own screen reader. It needs
macOS 13 or later, and runs on Apple silicon and Intel.

\`Ectoplasm-macos.zip\` is the terminal. To have something to try in it, get our
[version of fzf](https://osc508.github.io/downloads/fzf/) that supports OSC 508.

It doesn't update itself. The [README](https://github.com/$repo#readme) lists
the known problems.
NOTES
# It isn't marked as a pre-release, because GitHub's links to the latest
# download leave those out.
gh release create "$tag" "$out/Ectoplasm-macos.zip" "$out/SHA256SUMS.txt" \
  --repo "$repo" --target "$(git rev-parse HEAD)" --title "Ectoplasm ${tag#v}" --notes-file "$out/notes.md"

# Homebrew installs from this tap, so its cask needs the new version too.
tap=${TAP:-../homebrew-tap}
sum=$(shasum -a 256 "$out/Ectoplasm-macos.zip" | cut -d' ' -f1)
sed -i '' -e "s/^  version \".*\"/  version \"${tag#v}\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sum\"/" "$tap/Casks/ectoplasm.rb"
echo "Now commit and push $tap"
