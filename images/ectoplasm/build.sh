#!/bin/bash
# Makes every size of the app icon from icon.png. Needs ImageMagick 7. Run it
# after changing icon.png, which draw.mjs draws, and commit what it writes.
set -eu
cd "$(dirname "$0")/../.."
src=images/ectoplasm/icon.png
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# icon.png has the padding that a large icon needs. Small sizes are cut closer,
# or the prompt inside would be a smudge.
cp "$src" "$tmp/full.png"
magick "$src" -crop 1600x1600+224+280 +repage -resize 2048x2048 "$tmp/close.png"

# Linux and Windows show the icon as it is, so it needs its own round corners.
for n in full close; do
  magick "$tmp/$n.png" \( -size 2048x2048 xc:black -fill white -draw 'roundrectangle 0,0 2047,2047 450,450' \) \
    -alpha off -compose CopyOpacity -composite "$tmp/$n-round.png"
done
png() { # size file
  local from=full; [ "$1" -le 48 ] && from=close
  magick "$tmp/$from-round.png" -resize "$1x$1" -channel A -level 5%,100% +channel -strip "PNG32:$2"
}
for s in 16 32 64 128 256 512 1024 2048; do png $s images/gnome/$s.png; done
for s in 16 32 64 128 256 512 1024 2048; do cp images/gnome/$s.png images/gnome/nightly-$s.png; done
for s in 16 32 128 256 512 1024; do png $s images/icons/icon_$s.png; png $((s * 2)) "images/icons/icon_$s@2x.png"; done
for s in 16 20 24 32 40 48 64; do png $s "$tmp/w$s.png"; done
png 256 images/windows/icon.png
python3 - "$tmp" <<'PY'
# Windows wants bitmaps for the small sizes and a PNG for the largest one.
import struct, subprocess, sys
tmp, out, data = sys.argv[1], [], []
for size in (16, 20, 24, 32, 40, 48, 64):
    raw = subprocess.check_output(["magick", f"{tmp}/w{size}.png", "-flip", "-depth", "8", "BGRA:-"])
    stride = (size + 31) // 32 * 4
    mask = bytearray(stride * size)
    for y in range(size):
        for x in range(size):
            if raw[(y * size + x) * 4 + 3] == 0:
                mask[y * stride + x // 8] |= 0x80 >> (x % 8)
    head = struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0, len(raw) + len(mask), 0, 0, 0, 0)
    data.append((size, head + raw + bytes(mask)))
data.append((256, open("images/windows/icon.png", "rb").read()))
offset = 6 + 16 * len(data)
for size, d in data:
    out.append(struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(d), offset))
    offset += len(d)
open("dist/windows/ghostty.ico", "wb").write(struct.pack("<HHH", 0, 1, len(data)) + b"".join(out) + b"".join(d for _, d in data))
PY

# macOS cuts the corners itself.
mkdir -p images/Ghostty.icon/Assets
magick "$tmp/full.png" -resize 1024x1024 -strip images/Ghostty.icon/Assets/Ectoplasm.png
# The copies that the Mac app shows inside its windows keep Apple's margin.
a=macos/Assets.xcassets/AppIconImage.imageset
for p in "1024:macOS-AppIcon-1024px" "512:macOS-AppIcon-512px" "256:macOS-AppIcon-256px-128pt@2x"; do
  s=${p%%:*}; magick "$tmp/full-round.png" -resize "$((s * 824 / 1024))x" -background none -gravity center -extent "${s}x$s" -strip "PNG32:$a/${p#*:}.png"
done
