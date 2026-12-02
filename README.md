# agent-plugin-probes

How AI agent apps such as Claude Code, Codex and Cowork treat plugins, observed on specific
releases.

Each probe is a small plugin that asks one question about how an app loads, runs or delivers
plugins, and records what it finds. Each report records one run of a probe on one release of
one app.

## How it is organized

```
.claude-plugin/marketplace.json   the marketplace, one entry per probe
probes/<name>/plugin/             the probe plugin
probes/<name>/INSTRUCTIONS.md     how to run it
probes/<name>/reports/<date>-<app, version, platform>.md   one report per run
```

Every report has the same sections: Question, Tested on, Method, Observations, What this tells
a plugin author, and What it does not show.

A report is a narrative of what was measured. No output, log or record of a run is ever
committed, and a report names no account, organization, session or plugin identifier, user name
or home path.

A report describes only the release it names. A later release may behave differently.

## Probes

- `account-plugin-large-file`: whether large files in an account plugin are present and intact
  in a cloud session before the SessionStart hook runs.
- `cowork-local-hooks`: where a plugin's hooks run in a Cowork task set to run on the user's
  computer, what the prompt hook sees for a typed command, and whether a command's shell line
  runs.
- `sandbox-outbound-network`: what outbound network a plugin's process gets inside an agent
  app's sandbox: DNS, TCP to ports 443, 80 and 8080, HTTPS directly and through a proxy, and a
  WebSocket echo.

## Running a probe

1. Add the marketplace `Blue-Rocket/agent-plugin-probes` to the app.
2. Install only the probe you are running.
3. Follow `probes/<name>/INSTRUCTIONS.md`.
4. Remove the probe, and then the marketplace.

**Warning: while a probe is installed, its hooks run in every session that loads it, not only
the one you are testing in. Remove it as soon as the run is over.** The probes write records only
on the machine where their hooks run, and send nothing over the network, except
`sandbox-outbound-network`, which contacts the public hosts its instructions list. They still
add a little work to every session until they are removed.

## Contributing

Reports for new releases, other platforms and other apps are welcome. Copy the sections of an
existing report, describe what was measured and what was seen, and send the report alone, with
no output or logs.

## About

This is independent work by Blue Rocket. It is not affiliated with or endorsed by Anthropic or
OpenAI.

MIT licensed; see `LICENSE`.
