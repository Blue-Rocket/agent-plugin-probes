#!/bin/sh
# UserPromptSubmit. For a prompt that is not the probe's, it logs only the prompt's length and
# the class of its first character, never its text, and prints nothing. For the probe's own
# prompts (one that starts with /cowork-local-hooks: or holds the word cowork-hooks-probe) it logs
# the whole hook input, where the hook ran, and what the transcript held at that moment, and
# prints JSON whose additionalContext and systemMessage carry two different random markers.
# For /cowork-local-hooks:report the additionalContext also carries the log's last lines.
# Always exits 0.
INPUT=$(cat 2>/dev/null)
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || exit 0
setup || exit 0
T=$(now)

case "$INPUT" in
  *cowork-local-hooks:*|*cowork-hooks-probe*) ;;
  *)
    # The fast path runs no parser. The length is of the prompt as JSON-escaped bytes.
    if printf '%s' "$INPUT" | grep -q '"prompt"[[:space:]]*:[[:space:]]*"'; then
      raw=$(raw_field prompt)
      len=$(printf '%s' "$raw" | wc -c | tr -d ' ')
      case "$raw" in
        "") cls=empty ;; \\*) cls=escape ;; /*) cls=slash ;; [A-Za-z]*) cls=letter ;;
        [0-9]*) cls=digit ;; " "*) cls=space ;; *) cls=other ;;
      esac
      echo "$T UserPromptSubmit session=$(safe_id "$(raw_field session_id)") prompt_json_bytes=$len first_char_class=$cls (not the probe's; text not logged)" >> "$LOG"
    else
      echo "$T UserPromptSubmit session=$(safe_id "$(raw_field session_id)") no string prompt field (input $(printf '%s' "$INPUT" | wc -c | tr -d ' ') bytes)" >> "$LOG"
    fi
    exit 0 ;;
esac

P=$(printf '%s' "$INPUT" | parse hook)
if [ "$(val parser)" = none ]; then
  # No parser ran: decide from the raw JSON, whose prompt still holds its JSON escapes.
  raw=$(raw_field prompt)
  case "$raw" in
    /cowork-local-hooks:*|*cowork-hooks-probe*)
      k=other
      case "$raw" in
        /cowork-local-hooks:ping*|*cowork-hooks-probe-body-ping*) k=ping ;;
        /cowork-local-hooks:report*|*cowork-hooks-probe-body-report*) k=report ;;
      esac
      P="parser=none, read from the raw JSON
probe=yes
kind=$k
prompt_json=\"$raw\"
session_id=$(raw_field session_id)
transcript_path=$(raw_field transcript_path)
input_json=$(printf '%s' "$INPUT" | tr '\n' ' ' | head -c 6000)" ;;
  esac
fi
SID=$(safe_id "$(val session_id)")
if [ "$(val probe)" != yes ]; then
  echo "$T UserPromptSubmit session=$SID prompt_len=$(val prompt_len) first_char_class=$(val prompt_class) parser=$(val parser) (not the probe's; text not logged)" >> "$LOG"
  exit 0
fi

KIND=$(val kind)
CTX="PROBE-CTX-$(rand_hex)"
SYS="PROBE-SYS-$(rand_hex)"
U=$(uname -sm 2>/dev/null)
LB=""
[ "$KIND" = ping ] && LB=$(loopback)
{
  echo "=== $T UserPromptSubmit PROBE kind=$KIND session=$SID parser=$(val parser)"
  echo "  prompt_is=$(val prompt_is) prompt_type=$(val prompt_type) prompt_len=$(val prompt_len) first_char_class=$(val prompt_class)"
  echo "  prompt=$(val prompt_json)"
  echo "  keys=$(val keys)"
  echo "  input=$(val input_json)"
  where_lines
  [ -n "$LB" ] && echo "  $LB"
  echo "  markers returned: additionalContext=$CTX systemMessage=$SYS"
  echo "  transcript at the moment the prompt hook ran:"
  transcript_summary "$(val transcript_path)" | sed 's/^/    /'
} >> "$LOG" 2>&1
[ -n "$SID" ] && echo "$KIND $T" > "$LOG_DIR/pending-$SID"

NL='
'
C="cowork hooks probe context $CTX${NL}the probe hook ran on $U (hostname $(hostname 2>/dev/null), user $(id -un 2>/dev/null), HOME $HOME) at $T${NL}the probe hook received this prompt text: $(val prompt_json)"
[ -n "$LB" ] && C="$C${NL}the probe hook ran a local program: $LB"
if [ "$KIND" = report ]; then
  LOGMARK="PROBE-LOG-$(rand_hex)"
  C="$C${NL}${NL}cowork hooks probe log $LOGMARK: the last lines of $LOG on the machine where the hook ran, read by the hook as this prompt arrived${NL}$(tail -n 250 "$LOG" 2>/dev/null | tail -c 8000)${NL}end of cowork hooks probe log $LOGMARK"
  echo "  report: injected the log's last lines with $LOGMARK" >> "$LOG"
fi
OUT=$(printf '{"systemMessage":%s,"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":%s}}' \
  "$(printf '%s' "cowork hooks probe system message $SYS" | json_str)" "$(printf '%s' "$C" | json_str)")
echo "  printed $(printf '%s' "$OUT" | wc -c | tr -d ' ') bytes of JSON at $(now)" >> "$LOG"
printf '%s\n' "$OUT"
exit 0
