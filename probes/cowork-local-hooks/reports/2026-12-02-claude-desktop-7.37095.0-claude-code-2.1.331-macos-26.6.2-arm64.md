# cowork-local-hooks: Claude Desktop 7.37095.0, Claude Code 2.1.331, macOS 26.6.2 arm64, local Cowork task, 2026-12-02

## 1. Question

In a Cowork task that Claude Desktop runs on the user's computer ("Only on this computer"):
where does a plugin's command-type hook run, what does the `UserPromptSubmit` hook's `prompt`
field hold for a typed plugin command, does the command file's `!` shell line run, and can a hook
hand the model text?

## 2. Tested on

- App: Claude Desktop 7.37095.0, with Claude Code 2.1.331.
- Platform: macOS 26.6.2, arm64.
- Surface: a Cowork task with "Only on this computer" on; the plugin installed on the Claude
  account from a marketplace.
- Date: 2026-12-02. Times below are UTC.

## 3. Method

The run used an earlier version of this probe under another name. It behaved as the current
version does, except that its loopback check also looked at a fixed port and path, which the
current version no longer checks.

The probe has three hooks, `SessionStart`, `UserPromptSubmit` and `Stop`, which keep a record
where they run: under `~/Library/Logs/` when the machine is macOS, and under `/tmp` otherwise.
For a prompt that is not the probe's, the prompt hook records only the prompt's length and the
kind of its first character. For a prompt that is the probe's, it returns a system message and
additional context, each carrying a random marker, so the model can say whether either reached
it. The `ping` command's file holds a `!` shell line that prints a marker if the host runs it,
and the `report` command prints what the hooks recorded.

1. On claude.ai, under Customize, Plugins, added the marketplace and synced it, then added the
   plugin. The dialog shown on adding it warned that the plugin includes components that run
   code, and that in sessions on the user's computer it can run code there without asking. The
   plugin's page then showed 2 commands and 3 hooks.
2. Quit and reopened Claude Desktop, checked that the plugin was listed and enabled, and turned
   on the Cowork setting "Only on this computer", which had been off.
3. Started a new Cowork task and sent `hello`, then `/<plugin>:ping hello`. No permission prompt
   was shown. The ping command asks the model to report any markers it saw, what stood in place
   of the shell line, what it took to be the user's message, and what its own shell reports for
   the machine's name, user, home folder and installed plugins.
4. Sent `/<plugin>:report` alone.
5. With a shell on the Mac, looked for the probe's record under `~/Library/Logs/` and under
   `/tmp`.

## 4. Observations

Where the hooks ran:

- Every hook ran inside a Linux virtual machine on x86_64, not on the Mac. Its hostname was `vm`,
  the hooks ran as root with home `/root`, and their working directory was `/home/claude`.
- The hooks' environment set `CLAUDE_CODE_REMOTE=true` and
  `CLAUDE_CODE_ENTRYPOINT=remote_cowork`, the values a Cowork task in the cloud sets.
  `CLAUDE_CODE_IS_COWORK`, `CLAUDE_CODE_DESKTOP_APP_VERSION` and `CLAUDE_CODE_HOST_PLATFORM`
  were unset. `CLAUDE_PLUGIN_ROOT`, `CLAUDE_PLUGIN_DATA`, `CLAUDE_PROJECT_DIR`,
  `CLAUDE_ENV_FILE` and `CLAUDE_CODE_SESSION_ID` were set.
- The model's own shell ran in the same virtual machine, with the same session id as the hooks.
- A program the `SessionStart` hook started could listen on the virtual machine's loopback
  address and receive a connection from the hook.

Nothing on the Mac:

- No record was written on the Mac, checked three times in the three minutes after the task's
  last turn, and no file in Claude Desktop's application-support folder had been written by the
  task.
- Claude Desktop had copied the plugin's files to a local plugin store in its
  application-support folder, seen about 30 minutes after the plugin was added. The task did
  not run them from there.

The order of the hooks:

- The first `UserPromptSubmit`, for `hello`, ran 17 ms before `SessionStart`.
- `SessionStart` received the keys `cwd`, `hook_event_name`, `session_id`, `source` and
  `transcript_path`, with `source` set to `startup` and `transcript_path` empty.
- `Stop` ran after each of the first two turns.

The `prompt` field:

- For `hello`, 5 characters typed, the `prompt` field was 573 bytes as JSON-escaped text, and its
  first character was not a letter.
- For the typed commands, 32 and 28 characters, the `prompt` field was 172 and 168 characters.
  The hook's whole input held the probe's name somewhere, but the `prompt` field did not begin
  with `/` or with the command's name. The probe therefore treated both as not its own and
  recorded only their lengths, so their content is unknown.
- Neither length matched the model's account of what it was shown, nor the form in which
  Claude Code records a command's name and arguments.

The ping turn:

- The model saw no marker.
- The host did not run the command file's `!` line. In its place the model was told that the
  file's shell commands run only when the command's name is sent with no other words or files.
- The model took the user's message to be the typed command with its argument, together with
  the command file's own text.
- The model's shell described the same virtual machine. Its plugins folder held a `synced`
  folder, and a search for the probe's manifest found nothing.

The report turn, with the command sent alone:

- The host again did not run the `!` line. In its place the model was told to run the probe's
  report script, at a path under `/root/.claude/plugins/synced/`, and use its output. The
  plugin's files were there by this turn.
- The model ran the script with its own shell, in the virtual machine, and the script found the
  hooks' record under `/tmp` there. The model saw no text from a hook.

## 5. What this tells a plugin author

In a Cowork task set to "Only on this computer", a command-type plugin hook runs in the task's
Linux virtual machine, as root, not on the user's Mac. It cannot reach programs on the Mac, and
anything it writes stays in the virtual machine. The task sets the same environment as a Cowork
task in the cloud, so a plugin cannot use `CLAUDE_CODE_REMOTE` or `CLAUDE_CODE_ENTRYPOINT` to
tell the two apart. The plugin's files reach the virtual machine from the account's plugin sync.

A command file's `!` line runs only when the command is sent alone, and even then the host does
not run it: the model is asked to run it with its own shell, in the same virtual machine.

The `UserPromptSubmit` hook's `prompt` field held more than the text typed, both for a plain
message and for a typed plugin command, and for a command it did not begin with the command. A
hook that recognizes its command by the prompt's start misses it. `SessionStart` can run after
the first `UserPromptSubmit`, and its `transcript_path` can be empty.

## 6. What it does not show

- What the `prompt` field held, for a plain message or a typed plugin command.
- Whether a hook's `additionalContext` or `systemMessage` reaches the model in this setting: the
  hook returned nothing on those turns, because its check on the prompt did not match.
- Hooks of other types, such as `mcp_tool` hooks.
- Behavior with "Only on this computer" off.
- A second task, or another Desktop version.
- The version Desktop's plugin list displayed.
- One Mac, one account and one task only.

Note for the next run: match on the hook's whole input rather than on the start of the prompt,
so that the probe recognizes its own commands and returns its markers.
