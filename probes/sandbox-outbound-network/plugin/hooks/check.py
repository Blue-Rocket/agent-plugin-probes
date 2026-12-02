# The probe's checks, run by run.sh as: python3 -I check.py. Only the standard library.
# check.js is the same in JavaScript, for a machine without python3; keep the two in step.
#
# It prints one line per check: kind, target, result, elapsed milliseconds, and for TLS the
# certificate issuer's organization, which shows whether something between the sandbox and the
# host re-signs TLS. It prints no response body, no address of this machine, and no value of a
# proxy variable: for each proxy variable that is set, only whether its host is a loopback
# address and what kind of proxy it names.
import base64
import concurrent.futures
import errno
import hashlib
import http.client
import ipaddress
import os
import platform
import socket
import ssl
import sys
import time
import urllib.parse

# The hosts the probe contacts, and why each is here. Nothing else is contacted.
# example.com: reserved by IANA for examples, run for that purpose and stable for decades.
# github.com: a host a plugin is likely to need, and one sandboxes often allow by name.
# 1.1.1.1: Cloudflare's public resolver, which serves HTTPS with a certificate for the literal
#   address, so it tests a connection that needs no DNS lookup.
# portquiz.net: made for testing outbound ports; it answers HTTP on every TCP port, so 8080
#   tests an unusual port.
# ws.postman-echo.com and echo.websocket.org: two public WebSocket echo services. Either can
#   be down on its own, so two are used, and a failure of both says more than a failure of one.
DNS_NAMES = ['example.com', 'github.com', 'portquiz.net', 'ws.postman-echo.com', 'echo.websocket.org']
TCP_TARGETS = [('example.com', 443), ('github.com', 443), ('1.1.1.1', 443),
               ('example.com', 80), ('portquiz.net', 8080)]
HTTPS_TARGETS = [('example.com', 443, '/'), ('github.com', 443, '/'), ('1.1.1.1', 443, '/')]
HTTP_TARGETS = [('example.com', 80, '/'), ('portquiz.net', 8080, '/')]
WS_TARGETS = [('ws.postman-echo.com', 443, '/raw'), ('echo.websocket.org', 443, '/')]
# Through the proxy that a proxy variable names, when one is set.
PROXY_HTTPS_TARGETS = [('example.com', 443, '/'), ('1.1.1.1', 443, '/')]
PROXY_WS_TARGETS = [('ws.postman-echo.com', 443, '/raw')]

PER_CHECK = 8.0      # seconds for one check
WHOLE_RUN = 30.0     # seconds for every check together, run side by side
USER_AGENT = 'agent-plugin-probes/sandbox-outbound-network'
PROXY_VARS = ['HTTPS_PROXY', 'https_proxy', 'HTTP_PROXY', 'http_proxy', 'ALL_PROXY', 'all_proxy']


class Budget:
    def __init__(self, seconds=PER_CHECK):
        self.t0 = time.monotonic()
        self.seconds = seconds

    def left(self):
        r = self.seconds - (time.monotonic() - self.t0)
        if r <= 0:
            raise socket.timeout('check budget spent')
        return r

    def ms(self):
        return int((time.monotonic() - self.t0) * 1000)


class Http(Exception):
    """A non-network outcome that ends a check, such as a proxy refusing CONNECT."""


def classify(e):
    if isinstance(e, Http):
        return str(e)
    if isinstance(e, socket.gaierror):
        return 'dns-fail'
    if isinstance(e, ssl.SSLError):
        return 'tls-fail'
    if isinstance(e, (socket.timeout, TimeoutError)):
        return 'timeout'
    if isinstance(e, ConnectionRefusedError):
        return 'refused'
    if isinstance(e, ConnectionResetError):
        return 'reset'
    if isinstance(e, OSError) and e.errno is not None:
        if e.errno in (errno.ENETUNREACH, errno.EHOSTUNREACH):
            return 'unreachable'
        if e.errno == errno.EACCES or e.errno == errno.EPERM:
            return 'not-permitted'
        return 'error-' + (errno.errorcode.get(e.errno) or str(e.errno))
    return 'error-' + type(e).__name__


def addr_class(a):
    ip = ipaddress.ip_address(a)
    if ip.version == 4:
        if ip in ipaddress.ip_network('198.18.0.0/15'):
            return 'benchmark-range'
        if ip in ipaddress.ip_network('100.64.0.0/10'):
            return 'shared-range'
    if ip.is_loopback:
        return 'loopback'
    if ip.is_link_local:
        return 'link-local'
    if ip.is_private:
        return 'private'
    if ip.is_global:
        return 'public'
    return 'other'


def der_item(b, i):
    tag = b[i]
    n = b[i + 1]
    i += 2
    if n & 0x80:
        k = n & 0x7f
        n = int.from_bytes(b[i:i + k], 'big')
        i += k
    return tag, i, i + n


def issuer_org_from_der(der):
    """The issuer's organizationName from a DER certificate, read without verifying it."""
    try:
        _, s, _ = der_item(der, 0)            # Certificate
        _, s, e = der_item(der, s)            # TBSCertificate
        tag, cs, ce = der_item(der, s)
        i = ce if tag == 0xa0 else s          # skip the version
        _, _, i = der_item(der, i)            # serialNumber
        _, _, i = der_item(der, i)            # signature
        _, i, end = der_item(der, i)          # issuer: a SEQUENCE of SETs
        while i < end:
            _, si, se = der_item(der, i)      # SET
            j = si
            while j < se:
                _, ai, ae = der_item(der, j)  # AttributeTypeAndValue
                _, oi, oe = der_item(der, ai)
                if der[oi:oe] == b'\x55\x04\x0a':
                    _, vi, ve = der_item(der, oe)
                    return der[vi:ve].decode('utf-8', 'replace')
                j = ae
            i = se
    except Exception:
        return '(unreadable)'
    return '(none)'


def issuer_org(cert):
    for rdn in cert.get('issuer', ()):
        for k, v in rdn:
            if k == 'organizationName':
                return v
    return '(none)'


def q(s):
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"').replace('\n', ' ') + '"'


# --- the proxy variables --------------------------------------------------------------------

def proxy_lines():
    out = []
    for v in PROXY_VARS:
        val = os.environ.get(v)
        if not val:
            continue
        try:
            u = urllib.parse.urlsplit(val if '://' in val else 'http://' + val)
            host = u.hostname or ''
            scheme = u.scheme.lower()
        except Exception:
            out.append('  proxy_var %s=set host_loopback=unknown kind=unparseable' % v)
            continue
        kind = scheme if scheme in ('http', 'https') else ('socks' if scheme.startswith('socks') else 'other')
        out.append('  proxy_var %s=set host_loopback=%s kind=%s' % (v, host_is_loopback(host), kind))
    return out


def host_is_loopback(host):
    if not host:
        return 'unknown'
    if host.lower() == 'localhost':
        return 'yes'
    try:
        return 'yes' if ipaddress.ip_address(host).is_loopback else 'no'
    except ValueError:
        pass
    try:
        infos = socket.getaddrinfo(host, None)
        return 'yes' if infos and all(ipaddress.ip_address(i[4][0].split('%')[0]).is_loopback for i in infos) else 'no'
    except Exception:
        return 'unknown'


def pick_proxy():
    """The first http or https proxy that a proxy variable names, as (host, port, auth)."""
    for v in ['HTTPS_PROXY', 'https_proxy', 'ALL_PROXY', 'all_proxy']:
        val = os.environ.get(v)
        if not val:
            continue
        try:
            u = urllib.parse.urlsplit(val if '://' in val else 'http://' + val)
            if u.scheme.lower() not in ('http', 'https') or not u.hostname:
                continue
            auth = None
            if u.username is not None:
                raw = urllib.parse.unquote(u.username) + ':' + urllib.parse.unquote(u.password or '')
                auth = base64.b64encode(raw.encode()).decode()
            return (v, u.hostname, u.port or (443 if u.scheme.lower() == 'https' else 80), auth,
                    u.scheme.lower() == 'https')
        except Exception:
            continue
    return None


# --- connecting -----------------------------------------------------------------------------

def connect(host, port, b, proxy=None):
    if proxy is None:
        return socket.create_connection((host, port), timeout=b.left())
    _, phost, pport, auth, ptls = proxy
    s = socket.create_connection((phost, pport), timeout=b.left())
    if ptls:
        s = ssl.create_default_context().wrap_socket(s, server_hostname=phost)
    req = 'CONNECT %s:%d HTTP/1.1\r\nHost: %s:%d\r\nUser-Agent: %s\r\n' % (host, port, host, port, USER_AGENT)
    if auth:
        req += 'Proxy-Authorization: Basic %s\r\n' % auth
    s.sendall((req + '\r\n').encode())
    buf = b''
    while b'\r\n\r\n' not in buf:
        s.settimeout(b.left())
        chunk = s.recv(4096)
        if not chunk:
            s.close()
            raise Http('proxy-closed')
        buf += chunk
        if len(buf) > 65536:
            s.close()
            raise Http('proxy-bad-reply')
    parts = buf.split(b'\r\n', 1)[0].split()
    code = parts[1].decode('ascii', 'replace') if len(parts) > 1 else '?'
    if code != '200':
        s.close()
        raise Http('proxy-connect-' + code)
    return s


def tls(host, port, b, proxy=None):
    """A TLS socket, verified if it can be. Returns (socket, issuer org, verified)."""
    s = connect(host, port, b, proxy)
    s.settimeout(b.left())
    try:
        t = ssl.create_default_context().wrap_socket(s, server_hostname=host)
        return t, issuer_org(t.getpeercert()), 'yes'
    except ssl.SSLCertVerificationError as e:
        reason = (getattr(e, 'verify_message', '') or 'verify-failed').replace(' ', '-')
    # Verification failed: look again without verifying, only to read who issued the
    # certificate, which shows a proxy that re-signs TLS.
    s = connect(host, port, b, proxy)
    s.settimeout(b.left())
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    t = ctx.wrap_socket(s, server_hostname=host)
    return t, issuer_org_from_der(t.getpeercert(binary_form=True) or b''), 'no(' + reason + ')'


def get_status(s, host, path, b):
    req = 'GET %s HTTP/1.1\r\nHost: %s\r\nUser-Agent: %s\r\nAccept: */*\r\nConnection: close\r\n\r\n' % (
        path, host, USER_AGENT)
    s.settimeout(b.left())
    s.sendall(req.encode())
    r = http.client.HTTPResponse(s)
    r.begin()           # reads the status line and headers only; the body is never read
    return r.status


# --- the checks -----------------------------------------------------------------------------

def check_dns(name):
    b = Budget()
    infos = socket.getaddrinfo(name, 443, type=socket.SOCK_STREAM)
    addrs = sorted({i[4][0].split('%')[0] for i in infos})
    fams = sorted({'ipv4' if ':' not in a else 'ipv6' for a in addrs})
    classes = sorted({addr_class(a) for a in addrs})
    return 'ok', b.ms(), 'addresses=%d families=%s classes=%s' % (len(addrs), ','.join(fams), ','.join(classes))


def check_tcp(host, port):
    b = Budget()
    s = connect(host, port, b)
    s.close()
    return 'ok', b.ms(), ''


def check_https(host, port, path, proxy=None):
    b = Budget()
    s, org, verified = tls(host, port, b, proxy)
    extra = 'issuer_o=%s verified=%s tls=%s' % (q(org), verified, s.version())
    try:
        code = get_status(s, host, path, b)
    except Exception as e:
        return classify(e), b.ms(), extra + ' (after the handshake)'
    finally:
        s.close()
    if verified != 'yes':
        # A client that verifies certificates stops here; this one went on only to see whether
        # the host answers at all.
        return 'tls-fail', b.ms(), extra + ' unverified_get=http-%d' % code
    return 'http-%d' % code, b.ms(), extra


def check_http(host, port, path):
    b = Budget()
    s = connect(host, port, b)
    try:
        code = get_status(s, host, path, b)
    finally:
        s.close()
    return 'http-%d' % code, b.ms(), ''


def recv_exact(s, buf, n, b):
    while len(buf[0]) < n:
        s.settimeout(b.left())
        chunk = s.recv(65536)
        if not chunk:
            raise Http('closed')
        buf[0] += chunk
    out, buf[0] = buf[0][:n], buf[0][n:]
    return out


def check_ws(host, port, path, proxy=None):
    b = Budget()
    s, org, verified = tls(host, port, b, proxy)
    extra = 'issuer_o=%s verified=%s' % (q(org), verified)
    try:
        key = base64.b64encode(os.urandom(16)).decode()
        req = ('GET %s HTTP/1.1\r\nHost: %s\r\nUser-Agent: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
               'Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n') % (path, host, USER_AGENT, key)
        s.settimeout(b.left())
        s.sendall(req.encode())
        buf = [b'']
        while b'\r\n\r\n' not in buf[0]:
            s.settimeout(b.left())
            chunk = s.recv(4096)
            if not chunk:
                return 'closed-before-upgrade', b.ms(), extra
            buf[0] += chunk
        head, buf[0] = buf[0].split(b'\r\n\r\n', 1)
        lines = head.decode('latin-1').split('\r\n')
        parts = lines[0].split()
        code = parts[1] if len(parts) > 1 else '?'
        if code != '101':
            return 'http-' + code, b.ms(), extra + ' upgrade=no'
        want = base64.b64encode(hashlib.sha1((key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest()).decode()
        got = ''
        for ln in lines[1:]:
            k, _, v = ln.partition(':')
            if k.strip().lower() == 'sec-websocket-accept':
                got = v.strip()
        extra += ' upgrade=yes accept_ok=%s' % ('yes' if got == want else 'no')
        # One masked text frame holding a random marker, and nothing else.
        msg = ('sandbox-outbound-network-' + os.urandom(6).hex()).encode()
        mask = os.urandom(4)
        frame = bytes([0x81, 0x80 | len(msg)]) + mask + bytes(c ^ mask[i % 4] for i, c in enumerate(msg))
        s.settimeout(b.left())
        s.sendall(frame)
        others = 0
        while True:
            h = recv_exact(s, buf, 2, b)
            op = h[0] & 0x0f
            n = h[1] & 0x7f
            if n == 126:
                n = int.from_bytes(recv_exact(s, buf, 2, b), 'big')
            elif n == 127:
                n = int.from_bytes(recv_exact(s, buf, 8, b), 'big')
            m = recv_exact(s, buf, 4, b) if h[1] & 0x80 else None
            if n > 1 << 20:
                return 'frame-too-large', b.ms(), extra
            data = recv_exact(s, buf, n, b)
            if m:
                data = bytes(c ^ m[i % 4] for i, c in enumerate(data))
            if op == 8:
                return 'closed-by-server', b.ms(), extra + ' other_frames=%d' % others
            if op in (1, 2) and data == msg:
                return 'ok', b.ms(), extra + ' echo=yes other_frames=%d' % others
            others += 1     # a greeting or a ping; its content is not recorded
    finally:
        s.close()


def run(fn, *args):
    t0 = time.monotonic()
    try:
        return fn(*args)
    except Exception as e:
        return classify(e), int((time.monotonic() - t0) * 1000), ''


def main():
    started = time.monotonic()
    print('  interpreter=python3 %s' % platform.python_version())
    print('  openssl=%s' % ssl.OPENSSL_VERSION.replace(' ', '-'))
    for ln in proxy_lines():
        print(ln)
    proxy = pick_proxy()
    jobs = []
    for n in DNS_NAMES:
        jobs.append(('dns', n, check_dns, (n,)))
    for h, p in TCP_TARGETS:
        jobs.append(('tcp', '%s:%d' % (h, p), check_tcp, (h, p)))
    for h, p, path in HTTPS_TARGETS:
        jobs.append(('https-direct', '%s:%d' % (h, p), check_https, (h, p, path)))
    for h, p, path in HTTP_TARGETS:
        jobs.append(('http-direct', '%s:%d' % (h, p), check_http, (h, p, path)))
    for h, p, path in WS_TARGETS:
        jobs.append(('wss-direct', 'wss://%s%s' % (h, path), check_ws, (h, p, path)))
    if proxy:
        for h, p, path in PROXY_HTTPS_TARGETS:
            jobs.append(('https-via-proxy', '%s:%d' % (h, p), check_https, (h, p, path, proxy)))
        for h, p, path in PROXY_WS_TARGETS:
            jobs.append(('wss-via-proxy', 'wss://%s%s' % (h, path), check_ws, (h, p, path, proxy)))
        print('  via-proxy checks use the proxy that %s names' % proxy[0])
    else:
        print('  via-proxy checks: none, since no proxy variable names an http or https proxy')
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=len(jobs))
    futs = [pool.submit(run, fn, *args) for _, _, fn, args in jobs]
    concurrent.futures.wait(futs, timeout=WHOLE_RUN)
    for (kind, target, _, _), f in zip(jobs, futs):
        if f.done():
            result, ms, extra = f.result()
        else:
            result, ms, extra = 'timeout', int(WHOLE_RUN * 1000), '(still running when the run ended)'
        print('  check kind=%s target=%s result=%s ms=%d%s' % (kind, target, result, ms, (' ' + extra) if extra else ''))
    print('  checks took %d ms' % int((time.monotonic() - started) * 1000))
    sys.stdout.flush()
    # A lookup the resolver never answers cannot be stopped, so leave without waiting for it.
    os._exit(0)


main()
