<img src="images/windows/icon.png" width="128" alt="">

# Ectoplasm

Ectoplasm is an experimental terminal emulator for macOS, Linux and Windows
that supports [OSC 508](https://osc508.github.io).

OSC 508 is a draft escape sequence protocol that lets a terminal program
describe its interface using semantics similar to ARIA alongside each frame it
draws. OSC 508 support gives assistive technology such as screen readers access
to a semantic tree representation of the UI instead of a grid of characters.

Use Ectoplasm to try that with your own screen reader, or to test a program
you're adding OSC 508 to.

Ectoplasm is [Ghostty](https://github.com/ghostty-org/ghostty) with OSC 508
added. Its Windows app comes from
[GhostWin](https://github.com/shiweis/ghostwin), a Windows port of Ghostty. It
isn't affiliated with or supported by either project, so please [report its
problems here](https://github.com/osc508/ectoplasm/issues) and not to them.

## Status

There are [downloads for macOS, Windows and Linux](https://osc508.github.io/downloads/ectoplasm/).
Ectoplasm is based on development versions of Ghostty and GhostWin, and it
doesn't update itself.

Automated checks of what each app tells screen readers pass on all three
systems. The Mac app has also been tried with VoiceOver.

An early build of the Windows app had a short check with NVDA, by reading a log
of its speech and not by listening. It read a dialog, and the search field and
results in fzf, but said nothing for one press of an arrow key. The Windows app
hasn't been tried with Narrator or JAWS, and the Linux app hasn't been tried
with Orca, so expect rough edges on both.

Known problems:

- On Windows, NVDA doesn't echo what you type at an ordinary shell prompt. It
  does in the text fields of programs that support OSC 508.
- On Windows, you need a graphics driver with OpenGL 4.3. Without one, the
  window may stay empty.

## Installing

On macOS, with [Homebrew](https://brew.sh), first take fzf out of the way if you
already have it from there:

```sh
brew unlink fzf
```

Then install Ectoplasm, and a version of fzf that supports OSC 508, to try in
it:

```sh
brew install --cask osc508/tap/ectoplasm osc508/tap/fzf
```

On Windows, with [Scoop](https://scoop.sh):

```sh
scoop bucket add osc508 https://github.com/osc508/homebrew-tap
scoop install osc508/ectoplasm osc508/fzf
```

On Ubuntu 25.10 or later, and Debian 13 or later:

```sh
curl -LO https://github.com/osc508/ectoplasm/releases/latest/download/Ectoplasm-linux-amd64.deb
sudo apt install ./Ectoplasm-linux-amd64.deb
```

The [Ectoplasm page](https://osc508.github.io/downloads/ectoplasm/) has the other
downloads, for people without Homebrew or Scoop and for other Linux distributions
and processors.

## Building

You need the version of [Zig](https://ziglang.org/download/) that
[`build.zig.zon`](build.zig.zon) asks for, currently 0.17.1. Then get the source:

```sh
git clone https://github.com/osc508/ectoplasm
cd ectoplasm
```

### macOS

Install Xcode, then run this in the `ectoplasm` folder:

```sh
macos/ectoplasm.sh
open macos/build/Ectoplasm.app
```

The app is signed for use on your own Mac only.

### Linux

Install these packages:

- Ubuntu 26.10 or later, and Debian testing: `git libgtk-4-dev
  libgtk4-layer-shell-dev libadwaita-1-dev blueprint-compiler gettext
  libxml2-utils`
- Fedora: `git gtk4-devel gtk4-layer-shell-devel libadwaita-devel
  libglvnd-devel blueprint-compiler gettext`
- Arch Linux: `git gtk4 gtk4-layer-shell libadwaita blueprint-compiler gettext
  pkgconf`

blueprint-compiler has to be 0.20 or later. The one in Ubuntu 26.04 is older, so
build that yourself first:

```sh
sudo apt install git libgtk-4-dev libgtk4-layer-shell-dev libadwaita-1-dev meson python3-gi gettext libxml2-utils
git clone --branch v0.22.2 https://gitlab.gnome.org/GNOME/blueprint-compiler
cd blueprint-compiler
meson setup build --prefix="$HOME/.local"
meson install -C build
cd ..
export PATH="$HOME/.local/bin:$PATH"
export PYTHONPATH="$HOME/.local/lib/python3/dist-packages"
```

Then run this in the `ectoplasm` folder:

```sh
zig build -Doptimize=ReleaseFast
zig-out/bin/ectoplasm
```

### Windows

This works on Windows, and also on macOS and Linux if you want to build there
and copy `zig-out` across:

```sh
zig build -Dapp-runtime=win32 -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast
```

The app is `zig-out\bin\ectoplasm.exe`. Keep the `share` folder beside `bin`.

## Trying it out

The released versions of most programs don't support OSC 508, so you need one
that does. Our fork of fzf is a good first one. On macOS, Homebrew installs it as
`fzf`, as above. The [fzf page](https://osc508.github.io/downloads/fzf/) has
downloads for macOS, Linux and Windows.

To build it yourself, you need [Go](https://go.dev/dl/). Run this outside the
`ectoplasm` folder:

```sh
git clone -b osc508 https://github.com/osc508/fzf
cd fzf
go build
```

Turn on your screen reader, open Ectoplasm and run:

```sh
fzf
```

If you built it yourself, go to the `fzf` folder and run `./fzf` instead. In
PowerShell or the Windows command prompt, that's `.\fzf`.

Your screen reader should announce a search field. Type to filter the files, and
use the arrow keys to move through the results. To compare, run it again without
OSC 508:

```sh
fzf --no-semantic-tree
```

The [OSC 508 website](https://osc508.github.io) lists more programs, with
recordings of different screen readers.

## Settings

Ectoplasm has the same [settings as Ghostty](https://ghostty.org/docs/config),
but keeps them in a place of its own, so the two can be installed side by side:

| System | File |
| --- | --- |
| macOS | `~/Library/Application Support/io.github.osc508.ectoplasm/config.ghostty` |
| Linux | `~/.config/ectoplasm/config.ghostty` |
| Windows | `%LOCALAPPDATA%\ectoplasm\config.ghostty` |

There's one setting that Ghostty doesn't have. OSC 508 support is on by default,
and this turns it off:

```
semantic-tree = false
```

Programs still see `TERM=xterm-ghostty` and `TERM_PROGRAM=ghostty`, so they
recognise what the terminal can do.

## Licence

MIT, the same as Ghostty and GhostWin. See [LICENSE](LICENSE).
