#!/bin/sh
# SessionStart. Starts run.sh detached, so that the checks run in the background while the
# session goes on, and returns at once. It prints nothing and always exits 0.
INPUT=$(head -c 20000 2>/dev/null)
HERE=$(cd "$(dirname "$0")" && pwd) || exit 0
. "$HERE/lib.sh" || exit 0
setup
SRC=$(printf '%s' "$INPUT" | LC_ALL=C sed -n 's/.*"source"[[:space:]]*:[[:space:]]*"\([A-Za-z_-]*\)".*/\1/p' | head -n 1)
if command -v setsid >/dev/null 2>&1; then
  setsid sh "$HERE/run.sh" "${SRC:-unknown}" </dev/null >/dev/null 2>&1 &
else
  nohup sh "$HERE/run.sh" "${SRC:-unknown}" </dev/null >/dev/null 2>&1 &
fi
exit 0
