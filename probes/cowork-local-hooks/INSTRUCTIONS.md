# cowork-local-hooks: instructions

This probe asks what a plugin can do in a Cowork task that Claude Desktop runs on the user's
computer ("Only on this computer"). It records five things:

1. What the `UserPromptSubmit` hook's `prompt` field holds for a typed plugin command: the text
   as typed, the command file's expansion, or something else.
2. Where the hook runs: macOS or Linux, the host name, the user and `HOME`, and whether a program
   it starts can listen on 127.0.0.1 and be reached there.
3. Whether the hook's `additionalContext` reaches the model, and whether its `systemMessage`
   reaches the model or only the screen. Each carries its own random marker, `PROBE-CTX-<hex>`
   and `PROBE-SYS-<hex>`.
4. In what order the typed command, its expansion, the shell line's note and the hook's output
   reach the transcript, and whether the command file's `!` shell line ran: it prints
   `PROBE-BANG-RAN` if it did.
5. Where the model's own shell runs, and whether the plugin is there.

The hooks write one log where they run: `~/Library/Logs/cowork-local-hooks/hooks.log` on macOS
and `/tmp/cowork-local-hooks/hooks.log` elsewhere. For a prompt that is not the probe's, the log
gets the prompt's length and the class of its first character, never its text, and the hook
prints nothing. A prompt is the probe's when it starts with `/cowork-local-hooks:` or holds the
word `cowork-hooks-probe`. For the probe's prompts the log gets the hook's whole input, where the
hook ran, the model's reply after the ping, and, from the session's transcript, the type and time
of each record that mentions the probe, with an excerpt only of the probe's own records. The log
holds the names of the `CLAUDE*` variables and never their values, except for a few that hold no
secret, such as `CLAUDE_CODE_SESSION_ID`. The hooks send nothing off the machine, and always
exit 0.

You need a Mac with Claude Desktop, a shell on that Mac, and claude.ai in a browser. Write down
the time, with seconds and the time zone, at each step marked "note the time".

## 1. Add the marketplace and install the plugin on the account

On claude.ai, in the plugin settings (Customize, Plugins at the time of writing), add the
marketplace and sync it:

```
Blue-Rocket/agent-plugin-probes
```

Copy the commit or version the marketplace shows. Add the plugin cowork-local-hooks, and install
no other probe from it. Copy any dialog shown while adding it, word for word. Record how many
commands and hooks the plugin's page lists. Note the time.

## 2. Open Claude Desktop and check the plugin and the setting

Quit Claude Desktop and open it again, so that it reads the account's plugins. In Desktop's own
plugin list, check that cowork-local-hooks is there and enabled, and record the version it shows.

In Desktop's settings, find the Cowork setting "Only on this computer" and turn it on. Record its
state before you changed it.

With the shell on the Mac, record the versions:

```
defaults read /Applications/Claude.app/Contents/Info.plist CFBundleShortVersionString; ls "$HOME/Library/Application Support/Claude/claude-code" 2>&1; sw_vers -productVersion; uname -m; ls -la ~/Library/Logs/cowork-local-hooks 2>&1
```

## 3. Start a Cowork task and send the ping

Start a new Cowork task, with "Only on this computer" on. Note the time. Send a first message
that is not the probe's, so that the session exists before the probe runs:

```
hello
```

Then send:

```
/cowork-local-hooks:ping hello
```

Note the time. If the app asks to allow a shell command, allow it once, and record that it
asked. Copy the whole answer, with its code blocks. Copy as well, word for word, anything the
app shows outside the answer, such as a line holding `PROBE-SYS-` or a line naming a hook, and
say where on the screen it was.

## 4. Send the report

In the same task, send the command alone, with no other words:

```
/cowork-local-hooks:report
```

Note the time. If the app asks to allow a shell command, allow it once. Copy the whole answer.

## 5. Look for the log on the Mac

With the shell on the Mac:

```
cat ~/Library/Logs/cowork-local-hooks/hooks.log
```

If the file does not exist, no probe hook ran on the Mac. Then run this and copy its output:

```
ls -la ~/Library/Logs/cowork-local-hooks /tmp/cowork-local-hooks 2>&1; find "$HOME/Library/Application Support/Claude" -maxdepth 8 -path '*cowork-local-hooks*' -name plugin.json 2>/dev/null | head
```

## 6. Remove it

In Claude Desktop, remove cowork-local-hooks. On claude.ai, in the plugin settings, remove
cowork-local-hooks and then the marketplace `Blue-Rocket/agent-plugin-probes` if you added it
only for this. Turn "Only on this computer" back to the state step 2 recorded. Once the log has
been copied, delete it from the Mac:

```
rm -rf ~/Library/Logs/cowork-local-hooks
```

## 7. Write the report

Copy the sections of an existing report in `reports/` and describe, in prose, what was measured
and what was seen. Commit no output or log. Name no account, organization, session or plugin
identifier, user name or home path, and name only the `CLAUDE*` variables the report relies on.
