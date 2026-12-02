# Shared by the probe's scripts. Says where the log is, and holds the helpers: the time, a
# random marker, a JSON string encoder, the parser call, and the lines that say where a hook
# ran. Nothing here sends anything over the network or reads a secret.
umask 077
case "$(uname -s 2>/dev/null)" in
  Darwin) LOG_DIR="$HOME/Library/Logs/cowork-local-hooks" ;;
  *) LOG_DIR=/tmp/cowork-local-hooks ;;
esac
LOG="$LOG_DIR/hooks.log"
TAB=$(printf '\t')

setup() { mkdir -p "$LOG_DIR" 2>/dev/null; }

# now: UTC with milliseconds where the machine can give them, for ordering against the
# transcript's own timestamps. macOS date has no %N, so perl gives the milliseconds there.
now() {
  t=$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ 2>/dev/null)
  case "$t" in
    *N*|"") perl -MTime::HiRes=time -MPOSIX=strftime -e '$t=time; printf "%s.%03dZ", strftime("%Y-%m-%dT%H:%M:%S", gmtime($t)), ($t-int($t))*1000' 2>/dev/null \
              || date -u +%Y-%m-%dT%H:%M:%SZ ;;
    *) printf '%s' "$t" ;;
  esac
}

rand_hex() { od -An -N6 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n'; }

# json_str: reads text on stdin, prints it as one JSON string literal.
json_str() {
  LC_ALL=C tr -d '\000-\010\013\014\015\016-\037' \
    | LC_ALL=C sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e "s/$TAB/\\\\t/g" \
    | LC_ALL=C awk 'BEGIN{ORS=""; print "\""} NR>1{print "\\n"} {print} END{print "\""}'
}

# parse <mode> [args]: runs parse.js (macOS JavaScript for Automation) or parse.py on the
# hook input given on stdin, and prints key=value lines. On macOS python3 runs only when the
# command line tools are installed, since the stub otherwise opens an install dialog.
parse() {
  _in=$(cat)
  if [ "$(uname -s)" = Darwin ] && command -v osascript >/dev/null 2>&1; then
    _out=$(printf '%s' "$_in" | osascript -l JavaScript "$HERE/parse.js" "$@" 2>/dev/null)
    case "$_out" in *parser=*) printf '%s\n' "$_out"; return 0 ;; esac
  fi
  if [ "$(uname -s)" != Darwin ] || xcode-select -p >/dev/null 2>&1; then
    if command -v python3 >/dev/null 2>&1; then
      _out=$(printf '%s' "$_in" | python3 -I "$HERE/parse.py" "$@" 2>/dev/null)
      case "$_out" in *parser=*) printf '%s\n' "$_out"; return 0 ;; esac
    fi
  fi
  echo "parser=none"
}

# val <key>: the value of one key=value line in $P.
val() { printf '%s\n' "$P" | sed -n "s/^$1=//p" | head -n 1; }

# raw_field <name>: a string field read straight from the JSON in $INPUT, for the fast path
# that must not run a parser. Leaves JSON escapes in place.
raw_field() {
  printf '%s' "$INPUT" | LC_ALL=C sed -nE "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"(([^\"\\\\]|\\\\.)*)\".*/\\1/p" | head -n 1
}

safe_id() { printf '%s' "$1" | LC_ALL=C tr -cd 'A-Za-z0-9._-' | cut -c1-80; }

# where_lines: where this hook ran. Values only of variables that hold no secret; the
# CLAUDE* variables are listed by name.
where_lines() {
  echo "  uname=$(uname -a 2>/dev/null)"
  echo "  hostname=$(hostname 2>/dev/null) user=$(id -un 2>/dev/null) HOME=$HOME hook_cwd=$(pwd)"
  command -v sw_vers >/dev/null 2>&1 && echo "  macOS=$(sw_vers -productVersion 2>/dev/null)"
  echo "  CLAUDE_CODE_REMOTE=${CLAUDE_CODE_REMOTE-<unset>} CLAUDE_CODE_IS_COWORK=${CLAUDE_CODE_IS_COWORK-<unset>} CLAUDE_CODE_ENTRYPOINT=${CLAUDE_CODE_ENTRYPOINT-<unset>}"
  echo "  CLAUDE_CODE_DESKTOP_APP_VERSION=${CLAUDE_CODE_DESKTOP_APP_VERSION-<unset>} CLAUDE_CODE_HOST_PLATFORM=${CLAUDE_CODE_HOST_PLATFORM-<unset>} CLAUDE_CODE_SESSION_ID=${CLAUDE_CODE_SESSION_ID-<unset>}"
  echo "  CLAUDE_PLUGIN_ROOT=${CLAUDE_PLUGIN_ROOT-<unset>}"
  echo "  parent_program=$(ps -o comm= -p "$PPID" 2>/dev/null)"
}

# loopback: whether a program the hook starts can listen on 127.0.0.1 and be reached there.
# Nothing leaves the machine.
loopback() {
  if ! command -v nc >/dev/null 2>&1; then echo "loopback: no nc on this machine"; return; fi
  _port=$(( 49152 + ($$ % 10000) ))
  _tmp="$LOG_DIR/loopback.$$"
  nc -l 127.0.0.1 "$_port" > "$_tmp" 2>/dev/null &
  _lp=$!
  sleep 0.5 2>/dev/null || sleep 1
  printf 'cowork-hooks-probe-loopback\n' | nc -w 1 127.0.0.1 "$_port" >/dev/null 2>&1
  sleep 0.3 2>/dev/null || sleep 1
  kill "$_lp" 2>/dev/null
  _got=$(cat "$_tmp" 2>/dev/null); rm -f "$_tmp"
  if [ "$_got" = cowork-hooks-probe-loopback ]; then _r=yes; else _r=no; fi
  echo "loopback: listener on 127.0.0.1:$_port received the hook's bytes=$_r"
}

# transcript_summary <path>: one line per transcript record that mentions the probe, with its
# type, timestamp and which probe strings it holds; an excerpt only for the probe's own
# command records and hook output.
transcript_summary() {
  if [ -z "$1" ]; then echo "(no transcript path)"; return; fi
  if [ ! -f "$1" ]; then echo "(no transcript file at hook time: $1)"; return; fi
  echo "(transcript $(wc -c < "$1" | tr -d ' ') bytes, $(wc -l < "$1" | tr -d ' ') lines)"
  printf '' | parse transcript "$1" | grep -v '^parser='
}
