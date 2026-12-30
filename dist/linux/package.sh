#!/usr/bin/env bash
# Makes the Linux downloads of Ectoplasm for this computer's kind of processor:
# a .deb for Ubuntu and Debian, and an archive for other distributions. They
# end up in dist/linux/out, and nothing is published.
#
# Usage: dist/linux/package.sh VERSION      VERSION is a date, such as 2026.12.30
#
# The downloads only run with the same or newer versions of the C library, GTK
# and libadwaita as they were built with, so build them on the oldest system
# that they should support. .github/workflows/release.yml uses Debian 13. Orca
# needs GTK 4.18 to follow the focus, so older systems wouldn't be of use.
# Needs Zig, what the README lists for building, libbz2-dev, patchelf and
# dpkg-dev.
set -euo pipefail
cd "$(dirname "$0")/../.."
version=${1:?usage: dist/linux/package.sh VERSION}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?$ ]] || { echo "not a version: $version" >&2; exit 2; }
arch=$(dpkg --print-architecture)
out=$PWD/dist/linux/out
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rm -rf "$out"
mkdir -p "$out" "$work/lib"

# Zig looks for libbzip2.so, and Debian only has libbz2.so. The snap and
# Flatpak packages have the same workaround.
echo 'INPUT(libbz2.so)' > "$work/lib/libbzip2.so"

# Everything is kept in a folder of its own, because Ghostty's package has some
# of the same files. Without -Dcpu it would only run on processors like this one.
home=/usr/lib/ectoplasm
DESTDIR=$work/build zig build --prefix "$home" -Dinstalled-exe-path=/usr/bin/ectoplasm \
  -Doptimize=ReleaseFast -Dcpu=baseline -Dversion-string="$version" -Demit-docs=false \
  -fno-sys=gtk4-layer-shell -fno-sys=oniguruma --search-prefix "$work"

app=$work/build$home
rm -rf "$app/include"
# These complete the command "ghostty", which isn't what this one is called.
rm -rf "$app"/share/{bash-completion,zsh,fish}
strip --strip-unneeded "$app/bin/ectoplasm" "$app"/lib/*.so
# shellcheck disable=SC2016
patchelf --set-rpath '$ORIGIN/../lib' "$app/bin/ectoplasm"

commit=$(git rev-parse HEAD)
time=$(git log -1 --format=%ct)
cat > "$work/README.txt" <<TEXT
Ectoplasm $version

A terminal that lets programs describe their interface to screen readers with
OSC 508. It's an experimental version of Ghostty, and it isn't affiliated with
or supported by the Ghostty project, so please report problems to us:
https://github.com/osc508/ectoplasm/issues

How to install and use it: https://osc508.github.io/downloads/ectoplasm/
Source: https://github.com/osc508/ectoplasm/tree/$commit
TEXT
{ cat LICENSE; printf '\n\n----- JetBrains Mono, the built-in font -----\n\n'; cat src/font/res/OFL.txt; } > "$work/LICENSES.txt"

# The archive

name=ectoplasm-linux-$arch
mkdir "$work/$name"
cp -a "$app" "$work/$name/ectoplasm"
cp "$work/README.txt" "$work/LICENSES.txt" dist/linux/install.sh "$work/$name"
find "$work/$name" -exec touch -hd "@$time" {} +
tar -C "$work" --sort=name --owner=0 --group=0 --numeric-owner -czf "$out/Ectoplasm-linux-$arch.tar.gz" "$name"

# The .deb. The desktop only looks for these files in /usr/share.

deb=$work/deb
mkdir -p "$deb"/usr/{bin,lib,share/doc/ectoplasm} "$deb/DEBIAN"
cp -a "$app" "$deb$home"
ln -s ../lib/ectoplasm/bin/ectoplasm "$deb/usr/bin/ectoplasm"
for dir in applications metainfo dbus-1 icons kio nautilus-python; do
  mv "$deb$home/share/$dir" "$deb/usr/share/$dir"
done
mkdir -p "$deb/usr/lib/systemd"
mv "$deb$home/share/systemd/user" "$deb/usr/lib/systemd/user"
rmdir "$deb$home/share/systemd"
cp "$work/README.txt" "$deb/usr/share/doc/ectoplasm"
cp "$work/LICENSES.txt" "$deb/usr/share/doc/ectoplasm/copyright"

# Lists the packages with the libraries that it uses
mkdir "$work/debian"
echo "Source: ectoplasm" > "$work/debian/control"
depends=$(cd "$work" && dpkg-shlibdeps -O --ignore-missing-info -l"$deb$home/lib" "$deb$home/bin/ectoplasm" "$deb$home"/lib/*.so 2>/dev/null | sed -n 's/^shlibs:Depends=//p')
[[ $depends == *libgtk-4-1* ]] || { echo "couldn't find out which packages it needs" >&2; exit 1; }
cat > "$deb/DEBIAN/control" <<CONTROL
Package: ectoplasm
Version: $version
Architecture: $arch
Maintainer: OSC 508 <https://github.com/osc508>
Homepage: https://osc508.github.io/downloads/ectoplasm/
Section: x11
Priority: optional
Installed-Size: $(du -sk "$deb/usr" | cut -f1)
Depends: $depends
Description: Terminal with OSC 508, for screen readers
 An experimental version of Ghostty that lets programs in the terminal describe
 their interface to screen readers. It can be installed beside Ghostty.
CONTROL
find "$deb" -exec touch -hd "@$time" {} +
dpkg-deb --root-owner-group -b "$deb" "$out/Ectoplasm-linux-$arch.deb" > /dev/null

ls -l "$out"
