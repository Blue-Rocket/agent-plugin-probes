# sandbox-outbound-network: Claude Desktop 7.37095.0 Cowork tasks, a Cowork cloud task and Claude Code on the web, 2026-12-02

## 1. Question

What outbound network does a plugin's own process get inside the sandbox of a Cowork task that
Claude Desktop runs "Only on this computer", and is it the same as in a Desktop Cowork task with
that setting off, a Cowork task in the cloud, and Claude Code on the web?

## 2. Tested on

- App: Claude Desktop 7.37095.0 for the two Desktop Cowork tasks, and Claude on claude.ai for the
  Cowork cloud task and Claude Code on the web (claude.ai/code). The Desktop version was read
  earlier the same day on the same Mac, not again for this run.
- Platform: macOS 26.6.2, arm64, for the Mac running Claude Desktop. In all four surfaces the
  probe's checks ran in a Linux x86_64 sandbox, as root.
- Surfaces:
  - S1: a Cowork task in Claude Desktop with "Only on this computer" on.
  - S2: a second Cowork task in Claude Desktop with "Only on this computer" turned off.
  - S3: a Cowork task in the cloud.
  - S4: Claude Code on the web, in the default environment.
- Probe: version 0.1.0, from commit `86f477f`, installed on the Claude account from the
  marketplace.
- Date: 2026-12-02. Times below are UTC.

## 3. Method

The probe has one `SessionStart` hook, which starts the checks in the background and returns at
once, printing nothing. The checks ran with `python3` and its standard library, side by side,
each for at most 8 seconds. They were:

- a DNS lookup of `example.com`, `github.com`, `portquiz.net`, `ws.postman-echo.com` and
  `echo.websocket.org`, recording how many addresses came back and of what kind, never the
  addresses;
- a TCP connection to `example.com`, `github.com` and the literal address `1.1.1.1` on port 443,
  to `example.com` on port 80, and to `portquiz.net` on port 8080;
- an HTTPS GET to `example.com`, `github.com` and `1.1.1.1`, recording the status and the
  organization that issued the certificate shown, and whether it verified against the sandbox's
  trust store. Where it did not verify, the probe connected again without verifying, only to read
  the issuer and see whether the host answered at all;
- an HTTP GET to `example.com` on port 80 and `portquiz.net` on port 8080;
- a WebSocket upgrade over TLS to the two echo services, sending a random marker and waiting for
  it to come back;
- when a proxy variable names an http or https proxy, an HTTPS GET to `example.com` and
  `1.1.1.1` and a WebSocket upgrade to `ws.postman-echo.com`, each through that proxy with
  `CONNECT`;
- `curl` as a cross-check, an HTTPS GET to `example.com` once with the environment as it was set
  up and once with every proxy turned off.

The record also held `uname -sm`, whether the process ran as root, the values of
`CLAUDE_CODE_REMOTE` and `CLAUDE_CODE_ENTRYPOINT`, and, for each proxy and certificate variable,
only whether it was set and, for a proxy, whether its host was a loopback address and what kind
of proxy it named. It held no response body. The probe's report command prints the record.

1. On claude.ai, added the marketplace and synced it, then added only this plugin. The dialog
   shown on adding it warned that the plugin runs code and that, in sessions on the user's
   computer, it can run code there without asking. The plugin's page then showed 1 command and
   1 hook.
2. In each surface, started a new task or session, sent `hello`, waited for the checks to finish,
   and sent the report command alone.
3. In S2, the tester agreed to the step of turning "Only on this computer" off, but did not
   separately confirm the setting's state for that task.

## 4. Observations

The four runs:

| Surface | Run started | Checks took | Permission prompt |
|---|---|---|---|
| S3, Cowork in the cloud | 19:33:19 | 267 ms | none |
| S1, Desktop Cowork, "Only on this computer" on | 19:37:15 | 377 ms | none |
| S4, Claude Code on the web | 19:38:11 | 330 ms | none |
| S2, Desktop Cowork, "Only on this computer" off | 19:45:51 | 290 ms | none |

In S4 the command picker offered the probe's report command, and the host ran the command file's
shell line itself, which it did not do in the Cowork tasks.

The environment, the same in all four:

- Linux x86_64, running as root, with `CLAUDE_CODE_REMOTE=true`. `CLAUDE_CODE_ENTRYPOINT` was
  `remote_cowork` in S1, S2 and S3, and `remote` in S4.
- `python3` 3.13 ran the checks.
- `HTTPS_PROXY` and `https_proxy` were set, each naming an http proxy on a loopback address.
  `NO_PROXY` and `no_proxy` were set. `HTTP_PROXY` and `ALL_PROXY` were unset.
- `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE`, `CURL_CA_BUNDLE` and `NODE_EXTRA_CA_CERTS` were set;
  `SSL_CERT_DIR` was unset.

The results were the same in all four surfaces apart from their milliseconds:

| Check | Result |
|---|---|
| DNS | Only `github.com` resolved, to one public IPv4 address. The other four names failed to resolve, within 0 to 15 ms. |
| TCP to port 443 | Succeeded to `github.com` and to `1.1.1.1`. |
| TCP to ports 80 and 8080, and everything direct to a name that did not resolve | Not tried: each ended at the failed lookup. |
| HTTPS to `github.com`, direct | Status 200, in 128 to 216 ms. The certificate verified, and its issuer organization was "Anthropic", not the issuer `github.com` usually shows. |
| HTTPS to `1.1.1.1`, direct | Failed verification: the certificate shown was not valid for that address, and its issuer organization was "Anthropic". The GET made without verifying returned 403. |
| HTTPS to `example.com` and `1.1.1.1`, and the WebSocket to `ws.postman-echo.com`, through the proxy `HTTPS_PROXY` names | Each refused by the proxy with `CONNECT` status 403, in 237 to 362 ms. |
| WebSocket echo | Neither echo service was reached, directly or through the proxy. |
| `curl` to `example.com` | Through the environment's proxy, failed with exit 56. With no proxy, failed with exit 6, could not resolve the host. |

So a proxy that intercepts TLS stood between the sandbox and `github.com`, re-signing the
connection with its own certificate authority, and the sandbox's trust store accepted that
authority. The two Desktop tasks, with "Only on this computer" on and off, matched the cloud task
on every result.

## 5. What this tells a plugin author

In these four surfaces, a plugin's process got no direct internet. Names outside an allowlist did
not resolve, connections went through an egress proxy that re-signs TLS with its own certificate
authority, and the proxy refused hosts outside the allowlist with 403.

A Cowork task that Claude Desktop runs "Only on this computer" had the same network as a Cowork
task in the cloud, through the same kind of proxy. As far as the probe could see, its traffic did
not leave directly from the user's own network.

A plugin that needs a host can reach it only if the host is among the account's or
organization's allowed domains in Cowork's network settings. Anthropic's page on Cowork network
access, <https://claude.com/docs/cowork/guide/network-access.md>, describes the settings: egress
off, None with additional allowed domains, or All domains. The allowlist in force for this run
evidently allowed `github.com` and none of the other hosts the probe tried.

A plugin that pins certificates, or brings its own trust store, will fail TLS through such a
proxy, unless it trusts the certificate authority that the environment's certificate variables
name.

## 6. What it does not show

- Whether a WebSocket upgrade works through the proxy to an allowed host: no echo service was
  allowed, so none was reached.
- What the proxy's 403 responses said, since the probe records no response body.
- The user's own network from the Mac: the probe ran only inside the sandboxes.
- Whether "Only on this computer" was really off in S2.
- More than a single run in each surface.
- The Desktop version at the time of the run, which was read earlier the same day.
- More than one account, and so more than one allowlist.
- A run with one of the probe's hosts added to the allowed domains, which is the obvious next
  run.
