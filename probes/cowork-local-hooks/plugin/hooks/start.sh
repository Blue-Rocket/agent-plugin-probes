#!/bin/sh
# SessionStart: records in the probe's log where and when the hook ran, which fields the host
# passed, and the names (never the values) of the CLAUDE* variables; then, detached, whether a
# program it starts can be reached on 127.0.0.1. It prints nothing and always exits 0.
INPUT=$(head -c 200000 2>/dev/null)
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || exit 0
setup || exit 0
T=$(now)
P=$(printf '%s' "$INPUT" | parse hook)
{
  echo "=== $T SessionStart source=$(val source) session=$(val session_id) parser=$(val parser)"
  echo "  keys=$(val keys)"
  where_lines
  echo "  transcript_path=$(val transcript_path)"
  echo "  CLAUDE env names: $(env | sed -n 's/^\(CLAUDE[A-Z_]*\)=.*/\1/p' | sort | tr '\n' ' ')"
} >> "$LOG" 2>&1
nohup sh -c '. "$1/lib.sh"; HERE="$1"; echo "  $(now) after SessionStart of session $2: $(loopback)"' sh "$HERE" "$(val session_id)" \
  </dev/null >> "$LOG" 2>&1 &
exit 0
