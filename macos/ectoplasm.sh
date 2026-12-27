#!/bin/zsh
# Builds macos/build/Ectoplasm.app for Apple silicon and Intel, with an
# ad-hoc signature. That's enough to run it on this Mac, but not to give it to
# anyone else.
set -eu
cd "${0:a:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
# Programs are told the version of Ghostty. People see the app's own version.
version=${VERSION:-1.4.1}
app_version=${APP_VERSION:-$version}

zig build -Doptimize=ReleaseFast -Demit-macos-app=false -Dversion-string="$version"
env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin DEVELOPER_DIR="$DEVELOPER_DIR" \
  xcodebuild -project macos/Ghostty.xcodeproj -target Ghostty -configuration Release SYMROOT="$PWD/macos/build" build

app="macos/build/Ectoplasm.app"
plist="$app/Contents/Info.plist"
rm -rf "$app"
cp -cR macos/build/Release/Ghostty.app "$app"
# Xcode sets the name to that of the product.
/usr/libexec/PlistBuddy -c "Set :CFBundleName Ectoplasm" -c "Set :CFBundleShortVersionString $app_version" \
  -c "Set :CFBundleVersion $(git rev-list --count HEAD)" -c "Set :GhosttyCommit $(git rev-parse --short HEAD)" "$plist"
cp LICENSE "$app/Contents/Resources/LICENSE"
cp src/font/res/OFL.txt "$app/Contents/Resources/JetBrainsMono-OFL.txt"
codesign --force --sign - --preserve-metadata=entitlements,identifier "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
