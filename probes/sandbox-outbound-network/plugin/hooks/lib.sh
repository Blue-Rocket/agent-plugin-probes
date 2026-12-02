# Shared by the probe's scripts. Says where the record is, and holds the helpers: the time and
# the lock that keeps two runs from overlapping. Nothing here sends anything over the network or
# reads a secret.
umask 077
case "$(uname -s 2>/dev/null)" in
  Darwin) LOG_DIR="$HOME/Library/Logs/sandbox-outbound-network" ;;
  *) LOG_DIR=/tmp/sandbox-outbound-network ;;
esac
LOG="$LOG_DIR/network.log"
LOCK="$LOG_DIR/running"

setup() { mkdir -p "$LOG_DIR" 2>/dev/null && chmod 700 "$LOG_DIR" 2>/dev/null; return 0; }

# now: UTC with milliseconds where the machine can give them. macOS date has no %N, so perl
# gives the milliseconds there.
now() {
  t=$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ 2>/dev/null)
  case "$t" in
    *N*|"") perl -MTime::HiRes=time -MPOSIX=strftime -e '$t=time; printf "%s.%03dZ", strftime("%Y-%m-%dT%H:%M:%S", gmtime($t)), ($t-int($t))*1000' 2>/dev/null \
              || date -u +%Y-%m-%dT%H:%M:%SZ ;;
    *) printf '%s' "$t" ;;
  esac
}

# take_lock: succeeds when no other run holds the lock. A lock older than three minutes is
# left from a run that was killed, and is taken over.
take_lock() {
  if mkdir "$LOCK" 2>/dev/null; then return 0; fi
  if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +3 2>/dev/null)" ]; then
    rmdir "$LOCK" 2>/dev/null
    mkdir "$LOCK" 2>/dev/null && return 0
  fi
  return 1
}
