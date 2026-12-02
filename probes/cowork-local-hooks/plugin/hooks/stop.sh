#!/bin/sh
# Stop. After a turn the prompt hook marked as the probe's, logs the model's reply and what the
# transcript then holds about the probe, so the log shows the order of the typed command, its
# expansion, the shell line's note and the hook's output. After a turn whose prompt hook left
# no mark but whose transcript tail names a probe command, logs the transcript lines too. For
# any other turn it logs one line with no text. Prints nothing and always exits 0.
INPUT=$(cat 2>/dev/null)
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || exit 0
setup || exit 0
T=$(now)
SID=$(safe_id "$(raw_field session_id)")
TP=$(raw_field transcript_path)
PEND="$LOG_DIR/pending-$SID"
if [ -n "$SID" ] && [ -f "$PEND" ]; then
  P=$(printf '%s' "$INPUT" | parse hook message)
  {
    echo "=== $T Stop after a probe turn ($(cat "$PEND")) session=$SID parser=$(val parser)"
    echo "  keys=$(val keys) stop_hook_active=$(val stop_hook_active)"
    case "$(cat "$PEND")" in
      report*) echo "  last_assistant_message ($(val last_message_type), $(val last_message_len) chars), not logged after a report, since it repeats the log" ;;
      *) echo "  last_assistant_message ($(val last_message_type), $(val last_message_len) chars)=$(val last_message_json)" ;;
    esac
    echo "  transcript after the turn:"
    transcript_summary "$TP" | sed 's/^/    /'
  } >> "$LOG" 2>&1
  rm -f "$PEND"
elif [ -n "$TP" ] && [ -f "$TP" ] && tail -n 60 "$TP" 2>/dev/null | grep -q -F 'cowork-local-hooks:'; then
  {
    echo "=== $T Stop session=$SID: the transcript's last 60 lines name a probe command, but no prompt hook marked the turn"
    transcript_summary "$TP" | sed 's/^/    /'
  } >> "$LOG" 2>&1
else
  echo "$T Stop session=$SID (not a probe turn)" >> "$LOG"
fi
exit 0
