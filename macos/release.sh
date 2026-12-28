#!/bin/zsh
# Makes the Mac downloads: Ectoplasm, and the fork of fzf to try in it. Both
# are signed with a Developer ID and notarised by Apple, so that they open on
# any Mac. They end up in macos/build/download.
#
# Usage: macos/release.sh [--test | --publish]
#   --test     sign for this Mac only, and don't send anything to Apple
#   --publish  afterwards, put both on GitHub as a release
#
# Without --publish nothing is published. Signing opens a password prompt on
# the Mac, so run this where somebody can answer it.
#
# IDENTITY and PROFILE are the signing identity and the notarytool profile.
# FZF is a checkout of github.com/osc508/fzf, with github.com/osc508/go beside
# it in a folder called go.
set -eu
cd "${0:a:h}/.."

mode=${1:-}
[[ -z $mode || $mode == --test || $mode == --publish ]] || { echo "unknown option: $mode" >&2; exit 2; }
identity=${IDENTITY:-"Developer ID Application: Henry Catalini Smith (VN3Q2R77A3)"}
profile=${PROFILE:-box-notary}
fzf=${FZF:-../fzf-osc508}
repo=osc508/ectoplasm
out="$PWD/macos/build/download"
app="$out/Ectoplasm.app"

# What's signed has to be committed, and what's published has to be pushed too.
if [[ $mode != --test ]]; then
  for dir in . "$fzf" "$fzf/../go"; do
    [[ -z $(git -C "$dir" status --porcelain) ]] || { echo "$dir has changes that aren't committed" >&2; exit 1; }
    [[ $mode != --publish || -n $(git -C "$dir" branch -r --contains HEAD) ]] || { echo "$dir has commits that aren't pushed" >&2; exit 1; }
  done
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
mkdir -p "$out/fzf"
cp -cR macos/build/Ectoplasm.app "$app"

for arch in arm64 amd64; do
  (cd "$fzf" && CGO_ENABLED=0 GOOS=darwin GOARCH=$arch go build -trimpath -ldflags "-s -w" -o "$out/fzf-$arch")
done
lipo -create -output "$out/fzf/fzf" "$out/fzf-arm64" "$out/fzf-amd64"
rm "$out/fzf-arm64" "$out/fzf-amd64"
cp "$fzf/LICENSE" "$out/fzf/"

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
$sign --identifier io.github.osc508.fzf "$out/fzf/fzf"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$out/fzf/fzf"

pack() {
  rm -f "$out/Ectoplasm-macos.zip" "$out/fzf-osc508-macos.zip"
  ditto -c -k --keepParent "$app" "$out/Ectoplasm-macos.zip"
  ditto -c -k --keepParent "$out/fzf" "$out/fzf-osc508-macos.zip"
}
pack
if [[ $mode != --test ]]; then
  for zip in Ectoplasm-macos fzf-osc508-macos; do
    xcrun notarytool submit "$out/$zip.zip" --keychain-profile "$profile" --wait | tee "$out/$zip.log"
    grep -q "status: Accepted" "$out/$zip.log"
  done
  # The app carries Apple's answer, so it opens without a connection too. A
  # bare program can't, and is looked up when it first runs.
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

- \`Ectoplasm-macos.zip\` is the terminal.
- \`fzf-osc508-macos.zip\` is a version of fzf that supports OSC 508, to try in it.

It doesn't update itself. The [README](https://github.com/$repo#readme) lists
the known problems.
NOTES
# It isn't marked as a pre-release, because GitHub's links to the latest
# download leave those out.
gh release create "$tag" "$out/Ectoplasm-macos.zip" "$out/fzf-osc508-macos.zip" "$out/SHA256SUMS.txt" \
  --repo "$repo" --target "$(git rev-parse HEAD)" --title "Ectoplasm ${tag#v}" --notes-file "$out/notes.md"

# Homebrew installs from this tap, so its casks need the new version too.
tap=${TAP:-../homebrew-tap}
for cask in ectoplasm:Ectoplasm-macos fzf-osc508:fzf-osc508-macos; do
  sum=$(shasum -a 256 "$out/${cask#*:}.zip" | cut -d' ' -f1)
  sed -i '' -e "s/^  version \".*\"/  version \"${tag#v}\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sum\"/" "$tap/Casks/${cask%%:*}.rb"
done
echo "Now commit and push $tap"
