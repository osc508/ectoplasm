#!/usr/bin/env bash
# Installs, opens and removes both downloads that package.sh made. It uses sudo
# for the .deb, and ~/.local for the archive, so it's for a disposable machine.
# Needs xvfb, dbus and desktop-file-utils.
#
# Usage: dist/linux/test-package.sh VERSION
set -euo pipefail
cd "$(dirname "$0")/out"
version=${1:?usage: dist/linux/test-package.sh VERSION}
arch=$(dpkg --print-architecture)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# check COMMAND FOLDER: FOLDER is where the desktop finds the app's files
check() {
  local desktop=$2/applications/io.github.osc508.ectoplasm.desktop said
  said=$("$1" +version)
  [[ $said == "Ectoplasm $version"* ]] || fail "+version says: $said"
  desktop-file-validate "$desktop"
  grep -qx "TryExec=$1" "$desktop" || fail "$desktop doesn't start $1"
  grep -q "^Exec=$1 " "$2/dbus-1/services/io.github.osc508.ectoplasm.service" || fail "the D-Bus service doesn't start $1"
  # Opens a window with a program in it, which finds its terminfo and closes.
  rm -f "$work/ran"
  timeout 60 xvfb-run -a dbus-run-session -- env GDK_BACKEND=x11 "$1" --gtk-single-instance=false \
    -e sh -c "infocmp \"\$TERM\" > '$work/ran'" > "$work/log" 2>&1 || true
  grep -q ghostty "$work/ran" 2>/dev/null || { cat "$work/log" >&2; fail "$1 didn't run a program in a window"; }
}

sudo apt-get install -y "./Ectoplasm-linux-$arch.deb" > /dev/null
check /usr/bin/ectoplasm /usr/share
sudo apt-get remove -y ectoplasm > /dev/null
[[ ! -e /usr/bin/ectoplasm && ! -e /usr/lib/ectoplasm ]] || fail "removing the package left files behind"
echo "PASS: the .deb"

tar -C "$work" -xzf "Ectoplasm-linux-$arch.tar.gz"
install=$work/ectoplasm-linux-$arch/install.sh
"$install"
"$install" # again, as an update
check "$HOME/.local/bin/ectoplasm" "$HOME/.local/share"
"$install" --remove
left=$(find "$HOME/.local" -name '*ectoplasm*')
[[ -z $left ]] || fail "removing it left: $left"
echo "PASS: the archive"
