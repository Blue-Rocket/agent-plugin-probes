# account-plugin-large-file: instructions

This probe answers one question: when a plugin on a Claude account carries large files, are
they delivered into a Cowork cloud task and a Claude Code cloud session, present and intact,
before the plugin's first hook runs, and how soon after the plugin is added?

The plugin `account-plugin-large-file` carries three files of random bytes, 1 MB, 10 MB and
35 MB (47 MB in all), with their SHA-256 hashes in `payload/SHA256SUMS`. Its one hook, at
session start, writes what it finds to `/tmp/account-plugin-large-file/` in the sandbox: when
the hook started, the sandbox's uptime, whether each file was there and intact, the plugin's
folder, and whether a `.git` folder came with it. In a cloud session it then watches the files
once a second for 120 seconds and records any change. It prints nothing into the session, sends
nothing over the network, and reads no secret; it lists the names of `CLAUDE*` variables but
never their values. The command `/account-plugin-large-file:report` prints what it recorded.

Write down the time, with seconds and the time zone, at each step marked "note the time".

## 1. Add the marketplace and install the probe

On claude.ai, in the plugin settings (Settings, Customize, Plugins at the time of writing), add
this marketplace:

```
Blue-Rocket/agent-plugin-probes
```

Then open the plugin account-plugin-large-file in that marketplace and add it. Install no other
probe from it. Note the time.

If the marketplace shows a commit and a "Sync automatically" switch, copy the commit it shows.

## 2. A Cowork cloud task, started at once

Within a minute of adding the plugin, start a new Cowork task that runs in the cloud. Note the
time. As the first message, type:

```
/account-plugin-large-file:report
```

Copy the whole answer, including the code block.

Wait three minutes in the same task, so the watcher has finished, then type the same command
again and copy that answer too.

## 3. A second Cowork cloud task, a few minutes later

Start another new Cowork cloud task, at least five minutes after step 1. Note the time. Type:

```
/account-plugin-large-file:report
```

Copy the answer.

## 4. A Claude Code cloud session

Open claude.ai/code and start a new session in any repository; the probe touches no
repository. Note the time. Type:

```
/account-plugin-large-file:report
```

If Claude Code answers that it knows no such command, type this instead, which asks the model
to look for the probe without it:

```
Run this with the Bash tool and show me its output exactly, in one code block: ls -la /tmp/account-plugin-large-file ~/.claude/plugins ~/.claude/plugins/* 2>&1; find ~/.claude/plugins -maxdepth 6 -path '*account-plugin-large-file*' -name report.sh 2>/dev/null
```

Copy the answer.

## 5. Remove it

In the plugin settings on claude.ai, remove account-plugin-large-file, then remove the
marketplace `Blue-Rocket/agent-plugin-probes` if you added it only for this.

The records lived only in each task's sandbox, so nothing else needs deleting.

## 6. Write the report

Copy the sections of an existing report in `reports/` and describe, in prose, what was measured
and what was seen. Commit no output or log, and name no account, organization, session or
plugin identifier, user name or home path.

## If the marketplace refuses the probe

If adding the marketplace or the plugin fails, copy the message exactly. An uploaded plugin
can answer the same question for the upload route, which is a different route from an account
marketplace. Make a zip of the plugin folder:

```
cd probes/account-plugin-large-file/plugin && zip -r /tmp/account-plugin-large-file.zip .
```

Upload it in Cowork (Customize, Plugins, Add, Upload plugin at the time of writing), note the
time, and repeat steps 2 to 5, removing the uploaded plugin at the end. Say in the report that
the uploaded copy was the one tested.
