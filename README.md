<img src="images/windows/icon.png" width="128" alt="">

# Ectoplasm

An experimental terminal for trying [OSC 508](https://github.com/osc508), which
lets programs in a terminal describe their interface to screen readers. It runs
on macOS, Linux and Windows.

Ectoplasm is a build of [Ghostty](https://github.com/ghostty-org/ghostty) with
the OSC 508 patch, and its Windows app comes from
[GhostWin](https://github.com/shiweis/ghostwin). It isn't affiliated with
either project. Please don't report its bugs to them.

## State

There are no downloads yet, and the app doesn't look for updates.

## Building

You need the version of Zig that `build.zig.zon` asks for.

- macOS: `macos/ectoplasm.sh` builds `macos/build/Ectoplasm.app`. It needs
  Xcode.
- Linux: `zig build -Doptimize=ReleaseFast` builds `zig-out/bin/ectoplasm`. It
  needs GTK 4, libadwaita and blueprint-compiler.
- Windows: `zig build -Dapp-runtime=win32 -Dtarget=x86_64-windows-gnu
  -Doptimize=ReleaseFast` builds `zig-out/bin/ectoplasm.exe`, on any of the
  three systems.

## Settings

Settings work as they do in [Ghostty](https://ghostty.org/docs/config), but the
folder is called `ectoplasm`, for example
`~/.config/ectoplasm/config.ghostty`. Programs still see `TERM=xterm-ghostty`
and `TERM_PROGRAM=ghostty`, so that they recognise what the terminal can do.

## Merging from upstream

GhostWin merges Ghostty's changes regularly, so merging GhostWin brings in
both. Names inside the code are left as Ghostty's where nobody reads them, to
keep those merges small.

## Licence

MIT, like Ghostty and GhostWin. See [LICENSE](LICENSE).
