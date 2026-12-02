#!/bin/sh
# Prints the probe's record: where this script runs, whether a run is still going, then the
# record's last 300 lines. Run by /sandbox-outbound-network:report where the host runs a
# command's shell lines, or by hand.
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || { echo "lib.sh not found next to report.sh"; exit 0; }
echo "== report at $(now) on $(uname -sm 2>/dev/null)"
[ -d "$LOCK" ] && echo "== a run is still going; ask again in a minute for its results"
if [ -f "$LOG" ]; then
  echo "== $LOG, $(wc -l < "$LOG" | tr -d ' ') lines, the last 300"
  tail -n 300 "$LOG"
else
  echo "== no record at $LOG: no run has finished on this machine"
fi
echo "== end"
exit 0
