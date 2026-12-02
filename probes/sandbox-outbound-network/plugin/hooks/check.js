// The probe's checks for a machine without python3, run by run.sh as: node check.js. Only
// node's own modules. The same as check.py; keep the two in step, including the target list.
//
// It prints one line per check: kind, target, result, elapsed milliseconds, and for TLS the
// certificate issuer's organization, which shows whether something between the sandbox and the
// host re-signs TLS. It prints no response body, no address of this machine, and no value of a
// proxy variable: for each proxy variable that is set, only whether its host is a loopback
// address and what kind of proxy it names.
'use strict';
const crypto = require('crypto');
const dns = require('dns');
const net = require('net');
const tls = require('tls');

// The hosts the probe contacts, and why each is here. Nothing else is contacted.
// example.com: reserved by IANA for examples, run for that purpose and stable for decades.
// github.com: a host a plugin is likely to need, and one sandboxes often allow by name.
// 1.1.1.1: Cloudflare's public resolver, which serves HTTPS with a certificate for the literal
//   address, so it tests a connection that needs no DNS lookup.
// portquiz.net: made for testing outbound ports; it answers HTTP on every TCP port, so 8080
//   tests an unusual port.
// ws.postman-echo.com and echo.websocket.org: two public WebSocket echo services. Either can
//   be down on its own, so two are used, and a failure of both says more than a failure of one.
const DNS_NAMES = ['example.com', 'github.com', 'portquiz.net', 'ws.postman-echo.com', 'echo.websocket.org'];
const TCP_TARGETS = [['example.com', 443], ['github.com', 443], ['1.1.1.1', 443],
  ['example.com', 80], ['portquiz.net', 8080]];
const HTTPS_TARGETS = [['example.com', 443, '/'], ['github.com', 443, '/'], ['1.1.1.1', 443, '/']];
const HTTP_TARGETS = [['example.com', 80, '/'], ['portquiz.net', 8080, '/']];
const WS_TARGETS = [['ws.postman-echo.com', 443, '/raw'], ['echo.websocket.org', 443, '/']];
// Through the proxy that a proxy variable names, when one is set.
const PROXY_HTTPS_TARGETS = [['example.com', 443, '/'], ['1.1.1.1', 443, '/']];
const PROXY_WS_TARGETS = [['ws.postman-echo.com', 443, '/raw']];

const PER_CHECK = 8000;   // milliseconds for one check
const WHOLE_RUN = 30000;  // milliseconds for every check together, run side by side
const USER_AGENT = 'agent-plugin-probes/sandbox-outbound-network';
const PROXY_VARS = ['HTTPS_PROXY', 'https_proxy', 'HTTP_PROXY', 'http_proxy', 'ALL_PROXY', 'all_proxy'];

class Outcome extends Error {}   // a non-network outcome that ends a check, such as 'proxy-connect-407'

function classify(e) {
  if (e instanceof Outcome) return e.message;
  const c = e && e.code;
  if (c === 'ENOTFOUND' || c === 'EAI_AGAIN' || c === 'EAI_FAIL' || c === 'ENODATA') return 'dns-fail';
  if (c === 'ETIMEDOUT' || c === 'ETIMEOUT') return 'timeout';
  if (c === 'ECONNREFUSED') return 'refused';
  if (c === 'ECONNRESET') return 'reset';
  if (c === 'ENETUNREACH' || c === 'EHOSTUNREACH') return 'unreachable';
  if (c === 'EACCES' || c === 'EPERM') return 'not-permitted';
  if (e && (/^ERR_SSL|^ERR_TLS|CERT|SELF_SIGNED|UNABLE_TO/.test(String(c)) || /SSL|TLS/.test(String(e.message)))) return 'tls-fail';
  return 'error-' + (c || (e && e.name) || 'unknown');
}

function addrClass(a) {
  if (net.isIPv4(a)) {
    const p = a.split('.').map(Number);
    if (p[0] === 198 && (p[1] === 18 || p[1] === 19)) return 'benchmark-range';
    if (p[0] === 100 && p[1] >= 64 && p[1] <= 127) return 'shared-range';
    if (p[0] === 127) return 'loopback';
    if (p[0] === 169 && p[1] === 254) return 'link-local';
    if (p[0] === 10 || (p[0] === 172 && p[1] >= 16 && p[1] <= 31) || (p[0] === 192 && p[1] === 168)) return 'private';
    if (p[0] === 0 || p[0] >= 224) return 'other';
    return 'public';
  }
  const l = a.toLowerCase();
  if (l === '::1') return 'loopback';
  if (/^fe[89ab]/.test(l)) return 'link-local';
  if (/^f[cd]/.test(l)) return 'private';
  if (/^[23]/.test(l)) return 'public';
  return 'other';
}

function isLoopbackIp(a) {
  return (net.isIPv4(a) && a.split('.')[0] === '127') || a === '::1';
}

function q(s) { return '"' + String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\n/g, ' ') + '"'; }

// A deadline for one check: every wait in the check ends when it does.
function budget() {
  const t0 = Date.now();
  return {
    ms: () => Date.now() - t0,
    left: () => PER_CHECK - (Date.now() - t0),
  };
}

function withDeadline(b, promise, onTimeout) {
  return new Promise((resolve, reject) => {
    const left = b.left();
    if (left <= 0) { if (onTimeout) onTimeout(); reject(Object.assign(new Error('timeout'), { code: 'ETIMEDOUT' })); return; }
    const t = setTimeout(() => { if (onTimeout) onTimeout(); reject(Object.assign(new Error('timeout'), { code: 'ETIMEDOUT' })); }, left);
    promise.then((v) => { clearTimeout(t); resolve(v); }, (e) => { clearTimeout(t); reject(e); });
  });
}

// A reader over a socket: collects bytes and hands out exact counts or up to a separator.
function reader(sock) {
  let buf = Buffer.alloc(0);
  let waiter = null;
  let ended = null;
  sock.on('data', (d) => { buf = Buffer.concat([buf, d]); if (waiter) waiter(); });
  sock.on('end', () => { ended = new Outcome('closed'); if (waiter) waiter(); });
  sock.on('error', (e) => { ended = e; if (waiter) waiter(); });
  function wait(test) {
    return new Promise((resolve, reject) => {
      const check = () => {
        const r = test();
        if (r !== null) { waiter = null; resolve(r); return; }
        if (ended) { waiter = null; reject(ended); return; }
        waiter = check;
      };
      check();
    });
  }
  return {
    exact: (n) => wait(() => {
      if (buf.length < n) return null;
      const out = buf.subarray(0, n); buf = buf.subarray(n); return out;
    }),
    until: (sep) => wait(() => {
      const i = buf.indexOf(sep);
      if (i < 0) return null;
      const out = buf.subarray(0, i); buf = buf.subarray(i + sep.length); return out;
    }),
  };
}

// --- the proxy variables --------------------------------------------------------------------

function parseProxy(val) {
  try { return new URL(val.includes('://') ? val : 'http://' + val); } catch (e) { return null; }
}

function hostOf(u) { return u.hostname.replace(/^\[|\]$/g, ''); }

async function hostIsLoopback(host) {
  if (!host) return 'unknown';
  if (host.toLowerCase() === 'localhost') return 'yes';
  if (net.isIP(host)) return isLoopbackIp(host) ? 'yes' : 'no';
  try {
    const all = await withDeadline(budget(), dns.promises.lookup(host, { all: true }));
    return all.length && all.every((a) => isLoopbackIp(a.address)) ? 'yes' : 'no';
  } catch (e) { return 'unknown'; }
}

async function proxyLines() {
  const out = [];
  for (const v of PROXY_VARS) {
    const val = process.env[v];
    if (!val) continue;
    const u = parseProxy(val);
    if (!u) { out.push(`  proxy_var ${v}=set host_loopback=unknown kind=unparseable`); continue; }
    const scheme = u.protocol.replace(/:$/, '').toLowerCase();
    const kind = (scheme === 'http' || scheme === 'https') ? scheme : (scheme.startsWith('socks') ? 'socks' : 'other');
    out.push(`  proxy_var ${v}=set host_loopback=${await hostIsLoopback(hostOf(u))} kind=${kind}`);
  }
  return out;
}

// The first http or https proxy that a proxy variable names.
function pickProxy() {
  for (const v of ['HTTPS_PROXY', 'https_proxy', 'ALL_PROXY', 'all_proxy']) {
    const val = process.env[v];
    if (!val) continue;
    const u = parseProxy(val);
    if (!u) continue;
    const scheme = u.protocol.replace(/:$/, '').toLowerCase();
    if ((scheme !== 'http' && scheme !== 'https') || !u.hostname) continue;
    let auth = null;
    if (u.username) auth = Buffer.from(decodeURIComponent(u.username) + ':' + decodeURIComponent(u.password || '')).toString('base64');
    return { name: v, host: hostOf(u), port: Number(u.port) || (scheme === 'https' ? 443 : 80), auth, tls: scheme === 'https' };
  }
  return null;
}

// --- connecting -----------------------------------------------------------------------------

function rawConnect(host, port, b) {
  const s = net.connect({ host, port });
  return withDeadline(b, new Promise((resolve, reject) => {
    s.once('connect', () => resolve(s));
    s.once('error', reject);
  }), () => s.destroy());
}

async function connect(host, port, b, proxy) {
  if (!proxy) return rawConnect(host, port, b);
  let s = await rawConnect(proxy.host, proxy.port, b);
  if (proxy.tls) s = await tlsWrap(s, proxy.host, b, true);
  let req = `CONNECT ${host}:${port} HTTP/1.1\r\nHost: ${host}:${port}\r\nUser-Agent: ${USER_AGENT}\r\n`;
  if (proxy.auth) req += `Proxy-Authorization: Basic ${proxy.auth}\r\n`;
  const r = reader(s);
  s.write(req + '\r\n');
  const head = await withDeadline(b, r.until('\r\n\r\n'), () => s.destroy());
  const parts = head.toString('latin1').split('\r\n')[0].split(' ');
  const code = parts[1] || '?';
  if (code !== '200') { s.destroy(); throw new Outcome('proxy-connect-' + code); }
  s.removeAllListeners('data'); s.removeAllListeners('end'); s.removeAllListeners('error');
  return s;
}

function tlsWrap(sock, host, b, verify) {
  const opts = { socket: sock, rejectUnauthorized: verify };
  if (!net.isIP(host)) opts.servername = host;
  else opts.host = host;
  const t = tls.connect(opts);
  return withDeadline(b, new Promise((resolve, reject) => {
    t.once('secureConnect', () => resolve(t));
    t.once('error', reject);
  }), () => t.destroy());
}

function issuerOrg(t) {
  const c = t.getPeerCertificate();
  return (c && c.issuer && c.issuer.O) || '(none)';
}

// A TLS socket, verified if it can be, with the issuer's organization and whether it verified.
async function tlsTo(host, port, b, proxy) {
  try {
    const t = await tlsWrap(await connect(host, port, b, proxy), host, b, true);
    return { t, org: issuerOrg(t), verified: 'yes' };
  } catch (e) {
    if (classify(e) !== 'tls-fail' || !e.code) throw e;
    // Verification failed: look again without verifying, only to read who issued the
    // certificate, which shows a proxy that re-signs TLS.
    const t = await tlsWrap(await connect(host, port, b, proxy), host, b, false);
    return { t, org: issuerOrg(t), verified: `no(${e.code})` };
  }
}

async function getStatus(s, host, path, b) {
  const r = reader(s);
  s.write(`GET ${path} HTTP/1.1\r\nHost: ${host}\r\nUser-Agent: ${USER_AGENT}\r\nAccept: */*\r\nConnection: close\r\n\r\n`);
  // The status line only; the body is never read.
  const line = await withDeadline(b, r.until('\r\n'), () => s.destroy());
  const m = /^HTTP\/\d(?:\.\d)? (\d{3})/.exec(line.toString('latin1'));
  if (!m) throw new Outcome('bad-http-reply');
  return Number(m[1]);
}

// --- the checks -----------------------------------------------------------------------------

async function checkDns(name) {
  const b = budget();
  const all = await withDeadline(b, dns.promises.lookup(name, { all: true }));
  const addrs = [...new Set(all.map((a) => a.address))].sort();
  const fams = [...new Set(addrs.map((a) => (net.isIPv6(a) ? 'ipv6' : 'ipv4')))].sort();
  const classes = [...new Set(addrs.map(addrClass))].sort();
  return ['ok', b.ms(), `addresses=${addrs.length} families=${fams.join(',')} classes=${classes.join(',')}`];
}

async function checkTcp(host, port) {
  const b = budget();
  const s = await connect(host, port, b, null);
  s.destroy();
  return ['ok', b.ms(), ''];
}

async function checkHttps(host, port, path, proxy) {
  const b = budget();
  const { t, org, verified } = await tlsTo(host, port, b, proxy);
  const extra = `issuer_o=${q(org)} verified=${verified} tls=${t.getProtocol()}`;
  let code;
  try {
    code = await getStatus(t, host, path, b);
  } catch (e) {
    return [classify(e), b.ms(), extra + ' (after the handshake)'];
  } finally { t.destroy(); }
  if (verified !== 'yes') return ['tls-fail', b.ms(), extra + ` unverified_get=http-${code}`];
  return [`http-${code}`, b.ms(), extra];
}

async function checkHttp(host, port, path) {
  const b = budget();
  const s = await connect(host, port, b, null);
  try { return [`http-${await getStatus(s, host, path, b)}`, b.ms(), '']; } finally { s.destroy(); }
}

async function checkWs(host, port, path, proxy) {
  const b = budget();
  const { t, org, verified } = await tlsTo(host, port, b, proxy);
  let extra = `issuer_o=${q(org)} verified=${verified}`;
  try {
    const r = reader(t);
    const key = crypto.randomBytes(16).toString('base64');
    t.write(`GET ${path} HTTP/1.1\r\nHost: ${host}\r\nUser-Agent: ${USER_AGENT}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n` +
      `Sec-WebSocket-Key: ${key}\r\nSec-WebSocket-Version: 13\r\n\r\n`);
    const lines = (await withDeadline(b, r.until('\r\n\r\n'))).toString('latin1').split('\r\n');
    const code = lines[0].split(' ')[1] || '?';
    if (code !== '101') return [`http-${code}`, b.ms(), extra + ' upgrade=no'];
    const want = crypto.createHash('sha1').update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
    let got = '';
    for (const ln of lines.slice(1)) {
      const i = ln.indexOf(':');
      if (i > 0 && ln.slice(0, i).trim().toLowerCase() === 'sec-websocket-accept') got = ln.slice(i + 1).trim();
    }
    extra += ` upgrade=yes accept_ok=${got === want ? 'yes' : 'no'}`;
    // One masked text frame holding a random marker, and nothing else.
    const msg = Buffer.from('sandbox-outbound-network-' + crypto.randomBytes(6).toString('hex'));
    const mask = crypto.randomBytes(4);
    const body = Buffer.from(msg.map((c, i) => c ^ mask[i % 4]));
    t.write(Buffer.concat([Buffer.from([0x81, 0x80 | msg.length]), mask, body]));
    let others = 0;
    for (;;) {
      const h = await withDeadline(b, r.exact(2));
      const op = h[0] & 0x0f;
      let n = h[1] & 0x7f;
      if (n === 126) n = (await withDeadline(b, r.exact(2))).readUInt16BE(0);
      else if (n === 127) n = Number((await withDeadline(b, r.exact(8))).readBigUInt64BE(0));
      const m = (h[1] & 0x80) ? await withDeadline(b, r.exact(4)) : null;
      if (n > (1 << 20)) return ['frame-too-large', b.ms(), extra];
      let data = await withDeadline(b, r.exact(n));
      if (m) data = Buffer.from(data.map((c, i) => c ^ m[i % 4]));
      if (op === 8) return ['closed-by-server', b.ms(), extra + ` other_frames=${others}`];
      if ((op === 1 || op === 2) && data.equals(msg)) return ['ok', b.ms(), extra + ` echo=yes other_frames=${others}`];
      others += 1;   // a greeting or a ping; its content is not recorded
    }
  } finally { t.destroy(); }
}

async function run(fn, args) {
  const t0 = Date.now();
  try { return await fn(...args); } catch (e) { return [classify(e), Date.now() - t0, '']; }
}

async function main() {
  const started = Date.now();
  const out = [];
  out.push(`  interpreter=node ${process.versions.node}`);
  out.push(`  openssl=${process.versions.openssl}`);
  out.push(...await proxyLines());
  const proxy = pickProxy();
  const jobs = [];
  for (const n of DNS_NAMES) jobs.push(['dns', n, checkDns, [n]]);
  for (const [h, p] of TCP_TARGETS) jobs.push(['tcp', `${h}:${p}`, checkTcp, [h, p]]);
  for (const [h, p, path] of HTTPS_TARGETS) jobs.push(['https-direct', `${h}:${p}`, checkHttps, [h, p, path, null]]);
  for (const [h, p, path] of HTTP_TARGETS) jobs.push(['http-direct', `${h}:${p}`, checkHttp, [h, p, path]]);
  for (const [h, p, path] of WS_TARGETS) jobs.push(['wss-direct', `wss://${h}${path}`, checkWs, [h, p, path, null]]);
  if (proxy) {
    for (const [h, p, path] of PROXY_HTTPS_TARGETS) jobs.push(['https-via-proxy', `${h}:${p}`, checkHttps, [h, p, path, proxy]]);
    for (const [h, p, path] of PROXY_WS_TARGETS) jobs.push(['wss-via-proxy', `wss://${h}${path}`, checkWs, [h, p, path, proxy]]);
    out.push(`  via-proxy checks use the proxy that ${proxy.name} names`);
  } else {
    out.push('  via-proxy checks: none, since no proxy variable names an http or https proxy');
  }
  const results = jobs.map(() => null);
  const all = Promise.all(jobs.map(([, , fn, args], i) => run(fn, args).then((r) => { results[i] = r; })));
  await Promise.race([all, new Promise((resolve) => setTimeout(resolve, WHOLE_RUN))]);
  jobs.forEach(([kind, target], i) => {
    const [result, ms, extra] = results[i] || ['timeout', WHOLE_RUN, '(still running when the run ended)'];
    out.push(`  check kind=${kind} target=${target} result=${result} ms=${ms}${extra ? ' ' + extra : ''}`);
  });
  out.push(`  checks took ${Date.now() - started} ms`);
  process.stdout.write(out.join('\n') + '\n', () => process.exit(0));
}

main();
