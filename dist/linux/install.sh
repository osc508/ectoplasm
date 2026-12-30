#!/bin/sh
# Installs Ectoplasm for your own user, or updates it. It doesn't need sudo.
#
# Usage: ./install.sh            installs it in ~/.local
#        ./install.sh --remove   removes it again, and keeps your settings
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
home=$HOME/.local/lib/ectoplasm
command=$HOME/.local/bin/ectoplasm
id=io.github.osc508.ectoplasm

case ${1:-} in
  '' | --remove) ;;
  *) echo "Usage: ./install.sh [--remove]" >&2; exit 2 ;;
esac

if [ -z "${1:-}" ]; then
  # A new folder replaces the old one, so an Ectoplasm that's open keeps working.
  mkdir -p "$HOME/.local/lib" "$HOME/.local/bin"
  rm -rf "$home.new"
  cp -R "$here/ectoplasm" "$home.new"
  if ! problem=$("$home.new/bin/ectoplasm" +version 2>&1 >/dev/null); then
    rm -rf "$home.new"
    echo "Ectoplasm doesn't run on this computer, so it wasn't installed." >&2
    echo "It needs GTK 4.18, libadwaita 1.7 and glibc 2.41, or newer." >&2
    echo "$problem" >&2
    exit 1
  fi
fi

rm -rf "$home"
rm -f "$command" "$data/applications/$id.desktop" "$data/dbus-1/services/$id.service" \
  "$data/systemd/user/app-$id.service" "$data/metainfo/$id.metainfo.xml" \
  "$data"/icons/hicolor/*/apps/"$id.png"

if [ -n "${1:-}" ]; then
  echo "Ectoplasm is removed. Your settings are still in ${XDG_CONFIG_HOME:-$HOME/.config}/ectoplasm."
  exit 0
fi

mv "$home.new" "$home"
ln -s "$home/bin/ectoplasm" "$command"
# The desktop starts it by its full path, because ~/.local/bin may not be on
# the PATH there.
for file in "applications/$id.desktop" "dbus-1/services/$id.service" \
  "systemd/user/app-$id.service" "metainfo/$id.metainfo.xml"; do
  mkdir -p "$data/$(dirname "$file")"
  sed "s|/usr/bin/ectoplasm|$command|g" "$home/share/$file" > "$data/$file"
done
for icon in "$home"/share/icons/hicolor/*/apps/"$id.png"; do
  size=$(basename "$(dirname "$(dirname "$icon")")")
  mkdir -p "$data/icons/hicolor/$size/apps"
  cp "$icon" "$data/icons/hicolor/$size/apps/"
done

echo "Ectoplasm is installed. It should be among your apps. If it isn't, log out"
echo "and in again, or run $command"
