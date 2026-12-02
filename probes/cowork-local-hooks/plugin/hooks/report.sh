#!/bin/sh
# Prints the probe's log: where this script runs, then the log's last 400 lines. Run by
# /cowork-local-hooks:report where the host runs a command's shell lines, or by hand.
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || { echo "lib.sh not found next to report.sh"; exit 0; }
echo "== report at $(now) on $(uname -sm 2>/dev/null), hostname $(hostname 2>/dev/null), user $(id -un 2>/dev/null)"
if [ -f "$LOG" ]; then
  echo "== $LOG, $(wc -l < "$LOG" | tr -d ' ') lines, the last 400"
  tail -n 400 "$LOG"
else
  echo "== no log at $LOG: no probe hook has run on this machine"
fi
echo "== end"
exit 0
