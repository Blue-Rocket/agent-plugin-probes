# sandbox-outbound-network: instructions

This probe asks what outbound network a plugin's own process gets from inside an agent app's
sandbox. Its first target is a Cowork task in Claude Desktop with "Only on this computer" on,
where plugin hooks have been seen to run in a Linux virtual machine as root. It also runs in a
Cowork cloud task and in Claude Code on the web. It records six things:

1. Whether DNS resolves public names.
2. Whether a TCP connection to port 443 succeeds, by name and by a literal IP address.
3. Whether port 80 and an unusual port, 8080, can be reached.
4. Whether an HTTPS GET succeeds, directly and through a proxy that a proxy variable names, and
   which organization issued the certificate the sandbox was shown. An issuer other than the
   site's usual one means something between the sandbox and the site re-signs TLS.
5. Whether a WebSocket upgrade over TLS succeeds, and whether a message sent on it comes back.
6. Which proxy and certificate variables are set, by name only.

At session start the probe's one hook starts the checks in the background and returns at once,
printing nothing. The checks run side by side, each for at most 8 seconds, and the whole run
ends within about a minute. They use `python3` with only its standard library, or `node` where
`python3` is missing, and `curl` as a cross-check where it is present. The record says which ran.

For each check the record holds its kind, target, result (`ok`, `refused`, `timeout`,
`dns-fail`, `tls-fail`, `unreachable`, a proxy's refusal such as `proxy-connect-407`, or an HTTP
status such as `http-200`), the milliseconds it took, and for TLS the issuer's organization. For
a name, it holds how many addresses came back and of what kind (public, private, loopback and so
on), never the addresses. It also holds `uname -sm`, whether the process runs as root, and the
values of `CLAUDE_CODE_REMOTE` and `CLAUDE_CODE_ENTRYPOINT`. A proxy variable can carry a user
name and password, so for each one the record holds only its name, whether it is set, whether its
host is a loopback address, and whether it names an `http`, `https` or `socks` proxy. The record
holds no response body and no address of the machine itself.

The probe contacts only these public hosts, listed with the reason for each at the top of
`plugin/hooks/check.py`:

- `example.com`, on ports 443 and 80, a name reserved for examples;
- `github.com`, on port 443, a host a plugin is likely to need;
- `1.1.1.1`, on port 443, which serves HTTPS for the literal address, so needs no lookup;
- `portquiz.net`, on port 8080, a host made for testing outbound ports;
- `ws.postman-echo.com` and `echo.websocket.org`, two public WebSocket echo services.

It sends nothing about the user or the machine beyond what any connection reveals: the
connections carry a fixed `User-Agent`, and the WebSocket message is a random marker. An echo
service can be down on its own, which is why there are two; if one fails and the other works,
the failure is that service's, not the sandbox's.

The record is written where the hook runs, with mode 0600:
`~/Library/Logs/sandbox-outbound-network/network.log` on macOS and
`/tmp/sandbox-outbound-network/network.log` elsewhere. Every session that starts
while the probe is installed adds a run to it, unless a run is already going.

Write down the time, with seconds and the time zone, at each step marked "note the time".

## 1. Add the marketplace and install only this probe

On claude.ai, in the plugin settings (Customize, Plugins at the time of writing), add the
marketplace and sync it:

```
Blue-Rocket/agent-plugin-probes
```

Copy the commit or version the marketplace shows. Add the plugin sandbox-outbound-network, and
install no other probe from it. Copy any dialog shown while adding it, word for word. Note the
time.

## 2. Choose the surfaces

Run step 3 in each surface below, in this order. The first is the one this probe is for; the
rest are optional, and each is worth a run if there is time.

1. A Cowork task in Claude Desktop with "Only on this computer" on. Quit Claude Desktop and open
   it again, so that it reads the account's plugins, check that sandbox-outbound-network is in
   its plugin list and enabled, and record the version it shows. In Desktop's settings, find
   "Only on this computer", record its state, and turn it on. Record Desktop's version.
2. A Cowork task in Claude Desktop with "Only on this computer" off.
3. A Cowork task that runs in the cloud.
4. Claude Code on the web, at claude.ai/code, in any repository; the probe touches no
   repository.

## 3. Start a task and ask for the record

Start a new task or session in the surface. Note the time. Send one ordinary message, so that
the session starts and its hook runs:

```
hello
```

Wait about 60 seconds, so that the checks finish. Then send the command alone, with no other
words:

```
/sandbox-outbound-network:report
```

Note the time. If the app asks to allow a shell command, allow it once, and record that it
asked. Copy the whole answer, with its code block. If it says a run is still going, wait a
minute and send the command again.

If Claude Code on the web answers that it knows no such command, send this instead, which asks
the model to print the record without it:

```
Run this with the Bash tool and show me its output exactly, in one code block: sh "$(find "$HOME/.claude/plugins" -path '*sandbox-outbound-network*' -name report.sh 2>/dev/null | head -1)"; ls -la /tmp/sandbox-outbound-network 2>&1
```

## 4. Remove it

In Claude Desktop, remove sandbox-outbound-network. On claude.ai, in the plugin settings, remove
sandbox-outbound-network and then the marketplace `Blue-Rocket/agent-plugin-probes` if you added
it only for this. Turn "Only on this computer" back to the state step 2 recorded.

Once the record has been copied, delete it. On a Mac, if a run wrote one there:

```
rm -rf ~/Library/Logs/sandbox-outbound-network
```

In a sandbox that lasts beyond the task, such as a local Cowork virtual machine, ask the model
in a new task to run:

```
rm -rf /tmp/sandbox-outbound-network
```

A cloud task's sandbox is discarded with it.

## 5. Write the report

Write the report as `reports/<date>-<app, version, platform>.md` in this probe's folder, copying
the sections of a report from another probe: Question, Tested on, Method, Observations, What
this tells a plugin author, and What it does not show. Describe, in prose, what was measured and
what was seen. Commit no output, log or record of the run. Name no account, organization,
session or plugin identifier, user name or home path, and no address of the machine.
