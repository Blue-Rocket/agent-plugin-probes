# Shared by the probe's scripts. Defines where the probe keeps its records, how a file is
# hashed with whatever tool the machine has, and how one payload file is described.
PROBE_DIR=/tmp/account-plugin-large-file
PLUGINS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins"
NAMES="big-1m.bin big-10m.bin big-35m.bin"

now() { date -u +%Y-%m-%dT%H:%M:%S.%3NZ 2>/dev/null || date -u +%Y-%m-%dT%H:%M:%SZ; }
uptime_s() { cut -d' ' -f1 /proc/uptime 2>/dev/null || echo n/a; }

hash_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 "$1" | sed 's/.*= //'
  else echo no-hash-tool; fi
}

expected_of() { grep " $2\$" "$1/payload/SHA256SUMS" 2>/dev/null | cut -d' ' -f1; }

size_of() { stat -c %s "$1" 2>/dev/null || stat -f %z "$1" 2>/dev/null || echo '?'; }
mtime_of() { stat -c %y "$1" 2>/dev/null || stat -f %Sm "$1" 2>/dev/null || echo '?'; }

# describe <plugin root> <name>: one line saying whether the file is there, its size,
# mtime, and whether its hash matches the one the plugin carries. Prints "missing" when absent.
describe() {
  f="$1/payload/$2"
  if [ ! -e "$f" ]; then echo "$2 missing"; return; fi
  h=$(hash_of "$f"); e=$(expected_of "$1" "$2")
  if [ -z "$e" ]; then verdict="no-expected-hash"
  elif [ "$h" = "$e" ]; then verdict=INTACT
  else verdict=MISMATCH; fi
  echo "$2 present size=$(size_of "$f") mtime=$(mtime_of "$f") sha256=$h $verdict"
}
