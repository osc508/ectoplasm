#!/bin/zsh
# Checks that a build of Ectoplasm starts: it opens the app without your
# settings, waits for a window, and sees that it still runs after ten seconds.
# Then it quits that copy. An app can have a valid signature and still crash at
# once, when macOS doesn't let it load the frameworks that it needs.
#
# Usage: macos/check-app.sh path/to/Ectoplasm.app
set -eu
app=${1:?which app?}
app=${app:a}
binary="$app/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"

# Only a copy of exactly this app that wasn't there before is the one to check.
running() { ps -Axww -o pid=,command= | awk -v b="$binary" 'index($0, b) { print $1 }' | sort; }
before=$(running)
pid=
trap '[[ -z $pid ]] || kill $pid 2>/dev/null || true' EXIT
trap 'exit 1' INT TERM

windows() {
  osascript -l JavaScript - "$1" <<'JS'
ObjC.import("CoreGraphics");
function run([pid]) {
  const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(0, 0)));
  return list.filter((w) => w.kCGWindowOwnerPID == pid && w.kCGWindowLayer == 0 &&
    w.kCGWindowAlpha > 0 && w.kCGWindowBounds.Width >= 200 && w.kCGWindowBounds.Height >= 100).length;
}
JS
}

# It has to come to the front, because it opens its first window only then.
open -n "$app" --args --config-default-files=false --window-save-state=never \
  --confirm-close-surface=false --auto-update=off
start=$SECONDS
seen=0
while (( SECONDS - start < 10 || (seen == 0 && SECONDS - start < 30) )); do
  sleep 1
  [[ -n $pid ]] || pid=$(comm -13 <(echo "$before") <(running) | head -1)
  if [[ -z $pid ]]; then
    (( SECONDS - start < 10 )) && continue
    echo "$app didn't start" >&2; exit 1
  fi
  kill -0 $pid 2>/dev/null || { pid=; echo "$app stopped by itself after it was opened" >&2; exit 1; }
  (( seen )) || seen=$(windows $pid)
done
(( seen )) || { echo "$app didn't open a window" >&2; exit 1; }

kill $pid
for i in {1..50}; do
  kill -0 $pid 2>/dev/null || { pid=; echo "$app starts, opens a window and keeps running"; exit 0; }
  sleep 0.1
done
kill -9 $pid; pid=
echo "$app didn't quit" >&2
exit 1
