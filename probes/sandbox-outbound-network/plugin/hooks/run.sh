#!/bin/sh
# Run detached by start.sh, with the hook's source as its argument. Writes one run to the
# probe's record: where it ran, the names of the proxy and certificate variables that are set
# (never their values), the checks from check.py (or check.js where python3 is missing), and
# curl's view of one HTTPS GET where curl is present. The whole run ends within about 60
# seconds. It contacts only the hosts listed at the top of check.py and check.js, and
# example.com from curl.
HERE=$(cd "$(dirname "$0")" && pwd) || exit 0
. "$HERE/lib.sh" || exit 0
setup
take_lock || exit 0
TMP="$LOG_DIR/run.$$"
trap 'rm -f "$TMP"; rmdir "$LOCK" 2>/dev/null' EXIT
trap 'exit 0' HUP INT TERM
: > "$TMP"
chmod 600 "$TMP" 2>/dev/null

# with_limit <seconds> <command...>: runs the command, ended after the given seconds where the
# machine has timeout(1).
with_limit() {
  _s=$1; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$_s" "$@"; else "$@"; fi
}

{
  echo "=== run started $(now) hook_source=$1 probe_version=0.1.0"
  echo "  uname=$(uname -sm 2>/dev/null)"
  if [ "$(id -u 2>/dev/null)" = 0 ]; then echo "  root=yes"; else echo "  root=no"; fi
  echo "  CLAUDE_CODE_REMOTE=${CLAUDE_CODE_REMOTE-<unset>} CLAUDE_CODE_ENTRYPOINT=${CLAUDE_CODE_ENTRYPOINT-<unset>}"
  # Names only, never values: a proxy variable can carry a user name and password.
  _vars=""
  for v in HTTPS_PROXY https_proxy HTTP_PROXY http_proxy ALL_PROXY all_proxy NO_PROXY no_proxy \
           SSL_CERT_FILE SSL_CERT_DIR REQUESTS_CA_BUNDLE CURL_CA_BUNDLE NODE_EXTRA_CA_CERTS; do
    if eval "[ -n \"\${$v+x}\" ]"; then _vars="$_vars $v=set"; else _vars="$_vars $v=unset"; fi
  done
  echo " $_vars"
} >> "$TMP" 2>&1

if command -v python3 >/dev/null 2>&1 && python3 -I -c 'import ssl, socket, http.client' >/dev/null 2>&1; then
  with_limit 45 python3 -I "$HERE/check.py" >> "$TMP" 2>/dev/null \
    || echo "  check.py ended with status $? (124 means it was stopped at 45 seconds)" >> "$TMP"
elif command -v node >/dev/null 2>&1; then
  with_limit 45 node "$HERE/check.js" >> "$TMP" 2>/dev/null \
    || echo "  check.js ended with status $? (124 means it was stopped at 45 seconds)" >> "$TMP"
else
  echo "  interpreter=none: neither python3 nor node is here, so only curl ran" >> "$TMP"
fi

# curl as a cross-check: once as the environment sets it up, which uses a proxy variable if one
# is set, and once with every proxy turned off. Status, certificate check and time only.
if command -v curl >/dev/null 2>&1; then
  for mode in env direct; do
    if [ "$mode" = direct ]; then set -- --noproxy '*'; else set --; fi
    _w=$(with_limit 10 curl -sS -o /dev/null --max-time 8 "$@" \
           -w 'http_code=%{http_code} ssl_verify_result=%{ssl_verify_result} time_total=%{time_total}' \
           https://example.com/ 2>/dev/null)
    _rc=$?
    echo "  curl kind=https-curl-$mode target=example.com:443 exit=$_rc $_w" >> "$TMP"
  done
else
  echo "  curl: not here" >> "$TMP"
fi
echo "=== run finished $(now)" >> "$TMP"
cat "$TMP" >> "$LOG" 2>/dev/null
chmod 600 "$LOG" 2>/dev/null
exit 0
