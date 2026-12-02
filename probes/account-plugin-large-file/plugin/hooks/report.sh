#!/bin/sh
# Prints what the probe recorded: for the latest three sessions, what start.sh found when the
# hook ran and what the watcher saw after; then, now, every copy of this plugin under
# $PLUGINS and the state of its payload. It reads only the probe's records and the
# plugin's own files.
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || { echo "lib.sh not found next to report.sh"; exit 0; }
echo "== report at $(now), uptime $(uptime_s)s, $(uname -sm 2>/dev/null), host $(hostname 2>/dev/null)"
echo "CLAUDE_CODE_REMOTE=${CLAUDE_CODE_REMOTE-<unset>} CLAUDE_CODE_ENTRYPOINT=${CLAUDE_CODE_ENTRYPOINT-<unset>}"
echo "claude --version: $(timeout 5 claude --version 2>/dev/null | head -1)"
runs=$(ls -d "$PROBE_DIR"/run-* 2>/dev/null | sort | tail -3)
if [ -z "$runs" ]; then
  echo; echo "== no records in $PROBE_DIR: the SessionStart hook did not run here"
fi
for r in $runs; do
  echo; echo "== session record $(basename "$r")"
  cat "$r/start.txt" 2>&1
  echo "--- watcher log"
  if [ -f "$r/watch.log" ]; then cat "$r/watch.log"; else echo "(no watcher log)"; fi
done
echo; echo "== copies of the plugin now (the running one and any under $PLUGINS)"
copies=$( { echo "$HERE/.."; find "$PLUGINS" -maxdepth 6 -type f -name SHA256SUMS -path '*account-plugin-large-file*' 2>/dev/null | sed 's#/payload/SHA256SUMS$##'; } | while read -r p; do (cd "$p" 2>/dev/null && pwd -P); done | sort -u)
for c in $copies; do
  echo "-- $c ($(du -sk "$c" 2>/dev/null | cut -f1) KB)"
  for n in $NAMES; do describe "$c" "$n"; done
done
echo; echo "== .git directories under $PLUGINS"
find "$PLUGINS" -maxdepth 6 -name .git 2>/dev/null | while read -r g; do
  echo "$g $(du -sk "$g" 2>/dev/null | cut -f1) KB shallow=$([ -f "$g/shallow" ] && echo yes || echo no) commits=$(git --git-dir="$g" rev-list --count HEAD 2>/dev/null)"
done
echo "== end"
