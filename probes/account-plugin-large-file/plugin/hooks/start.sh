#!/bin/sh
# The probe's only hook, run at SessionStart. Records under /tmp/account-plugin-large-file whether
# the plugin's payload files are present and intact when the hook runs, and where and when it
# ran; then, in a cloud session or when a file is missing or wrong, starts a detached watcher
# that records for 120s when the files change. It prints nothing, reads no secret, sends
# nothing over the network, and always exits 0.
T0=$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ 2>/dev/null || date -u)
U0=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
INPUT=$(cat 2>/dev/null | head -c 4000)
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || exit 0
ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$HERE/.." && pwd)}"
mkdir -p "$PROBE_DIR" 2>/dev/null || exit 0
RUN="$PROBE_DIR/run-$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$RUN" 2>/dev/null || exit 0
{
  echo "hook_started=$T0"
  echo "uptime_at_hook_start_s=$U0"
  # The processes above the hook, with the uptime at which each started, so that the
  # session's own start can be told apart from the hook's.
  tck=$(getconf CLK_TCK 2>/dev/null || echo 100)
  p=$PPID; i=0
  while [ -n "$p" ] && [ "$p" -gt 1 ] && [ $i -lt 6 ] && [ -r "/proc/$p/stat" ]; do
    st=$(sed 's/.*) //' "/proc/$p/stat" | cut -d' ' -f20)
    echo "ancestor pid=$p started_at_uptime_s=$(awk -v s="$st" -v t="$tck" 'BEGIN{printf "%.2f", s/t}') name=$(cat /proc/$p/comm 2>/dev/null)"
    p=$(sed 's/.*) //' "/proc/$p/stat" | cut -d' ' -f2); i=$((i+1))
  done
  echo "hook_source=$(printf '%s' "$INPUT" | sed -n 's/.*"source" *: *"\([^"]*\)".*/\1/p')"
  echo "uname=$(uname -sm 2>/dev/null) host=$(hostname 2>/dev/null) user=$(id -un 2>/dev/null) home=$HOME"
  echo "CLAUDE_CODE_REMOTE=${CLAUDE_CODE_REMOTE-<unset>}"
  echo "CLAUDE_CODE_ENTRYPOINT=${CLAUDE_CODE_ENTRYPOINT-<unset>}"
  echo "CLAUDE_CODE_REMOTE_ENVIRONMENT_TYPE=${CLAUDE_CODE_REMOTE_ENVIRONMENT_TYPE-<unset>}"
  echo "CLAUDE_PLUGIN_ROOT=${CLAUDE_PLUGIN_ROOT-<unset>}"
  # Names only, never values: some of these variables can hold tokens.
  echo "env_names=$(env | sed -n 's/^\(CLAUDE[A-Z_]*\)=.*/\1/p' | sort | tr '\n' ' ')"
  echo "plugin_root=$ROOT"
  echo "plugin_root_real=$(cd "$ROOT" 2>/dev/null && pwd -P)"
  echo "plugin_version=$(sed -n 's/.*"version" *: *"\([^"]*\)".*/\1/p' "$ROOT/.claude-plugin/plugin.json" 2>/dev/null)"
  echo "--- payload at hook start"
  for n in $NAMES; do describe "$ROOT" "$n"; done
  echo "hashing_done=$(now) uptime_s=$(uptime_s)"
  echo "--- plugin root"
  ls -la "$ROOT" "$ROOT/payload" 2>&1
  echo "plugin_root_kb=$(du -sk "$ROOT" 2>/dev/null | cut -f1)"
  echo "--- git metadata near the plugin (a .git here means a clone was delivered)"
  d="$ROOT"; i=0
  while [ "$d" != / ] && [ $i -lt 6 ]; do
    [ -e "$d/.git" ] && echo "$d/.git exists ($(du -sk "$d/.git" 2>/dev/null | cut -f1) KB, shallow=$([ -f "$d/.git/shallow" ] && echo yes || echo no))"
    d=$(dirname "$d"); i=$((i+1))
  done
  echo "--- $PLUGINS, three levels"
  find "$PLUGINS" -maxdepth 3 2>/dev/null | head -60
} > "$RUN/start.txt" 2>&1

need=no
[ "${CLAUDE_CODE_REMOTE-}" = true ] && need=yes
grep -q -e ' missing$' -e ' MISMATCH$' "$RUN/start.txt" && need=yes
if [ "$need" = yes ]; then
  if command -v setsid >/dev/null 2>&1; then
    setsid sh "$HERE/watch.sh" "$ROOT" "$RUN" </dev/null >/dev/null 2>&1 &
  else
    nohup sh "$HERE/watch.sh" "$ROOT" "$RUN" </dev/null >/dev/null 2>&1 &
  fi
  echo "watcher_started=$(now) pid=$!" >> "$RUN/start.txt"
else
  echo "watcher not started: not a cloud session and every file intact" >> "$RUN/start.txt"
fi
echo "hook_finished=$(now) uptime_s=$(uptime_s)" >> "$RUN/start.txt"
exit 0
