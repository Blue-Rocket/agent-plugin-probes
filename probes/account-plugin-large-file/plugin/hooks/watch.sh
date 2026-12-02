#!/bin/sh
# Started detached by start.sh. Once a second for 120 seconds, looks at each payload file's
# size and mtime, and writes a line to watch.log only when that changes, with a heartbeat
# every 15 seconds; a file whose size changes is hashed once when it stops changing. It
# reads only the plugin's own files and writes only under /tmp/account-plugin-large-file.
ROOT="$1"; RUN="$2"
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh" || exit 0
LOG="$RUN/watch.log"
state() {
  for n in $NAMES; do
    f="$ROOT/payload/$n"
    if [ -e "$f" ]; then printf '%s=%s@%s ' "$n" "$(size_of "$f")" "$(stat -c %Y "$f" 2>/dev/null)"
    else printf '%s=missing ' "$n"; fi
  done
  [ -d "$ROOT" ] || printf 'root=missing'
}
prev=$(state); changed_at=""; hashed_for=""
echo "$(now) up=$(uptime_s) watcher start: $prev" >> "$LOG"
i=0
while [ $i -lt 120 ]; do
  sleep 1; i=$((i+1))
  cur=$(state)
  if [ "$cur" != "$prev" ]; then
    echo "$(now) up=$(uptime_s) t=${i}s CHANGE: $cur" >> "$LOG"
    prev="$cur"; changed_at=$i
  elif [ -n "$changed_at" ] && [ "$hashed_for" != "$cur" ] && [ $((i - changed_at)) -ge 2 ]; then
    for n in $NAMES; do echo "$(now) t=${i}s settled: $(describe "$ROOT" "$n")" >> "$LOG"; done
    hashed_for="$cur"
  fi
  [ $((i % 15)) -eq 0 ] && echo "$(now) up=$(uptime_s) t=${i}s tick" >> "$LOG"
done
echo "$(now) up=$(uptime_s) watcher end: $(state)" >> "$LOG"
for n in $NAMES; do echo "$(now) end: $(describe "$ROOT" "$n")" >> "$LOG"; done
