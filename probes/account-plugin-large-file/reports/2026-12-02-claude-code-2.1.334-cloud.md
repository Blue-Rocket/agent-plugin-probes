# account-plugin-large-file: Claude Code 2.1.334, cloud, 2026-12-02

## 1. Question

When a plugin installed on a Claude account from a marketplace carries 47 MB of files, are those
files present and intact in a Cowork cloud task and a Claude Code cloud session when the plugin's
SessionStart hook runs, and how soon after the plugin is added?

## 2. Tested on

- App: Claude on claude.ai: Cowork tasks that run in the cloud, and Claude Code on the web
  (claude.ai/code).
- Version: Claude Code 2.1.334 in the first Cowork task. The other sessions' versions were not
  recorded.
- Platform: the Anthropic-hosted cloud sandbox of each task or session.
- Surface: an account marketplace with "Sync automatically" on; plugin files delivered by the
  account's plugin sync.
- Date: 2026-12-02. Times below are UTC.

## 3. Method

The run used the earlier version of this probe under its old name, with identical behavior.

The probe carries three files of random bytes, 1 MB, 10 MB and 35 MB, and their SHA-256 hashes.
Its SessionStart hook records the time, the sandbox's uptime, the start time of the processes
above it, whether each file is present and matches its hash, the plugin's folder and whether a
`.git` folder came with it. In a cloud session it then watches the files once a second for 120
seconds. The command `/<plugin>:report` prints what was recorded.

1. Added the marketplace on claude.ai and then the plugin.
2. Started Cowork cloud task A within a minute and ran the report; resumed the same task three
   minutes later and ran it again.
3. Started Cowork cloud task B more than eight minutes after the add and ran the report.
4. Started a Claude Code session on claude.ai/code (environment Default, a repository of the
   tester's) and ran the report.
5. Removed the plugin and then the marketplace.

The steps were carried out in a browser on a Mac by a Claude session.

## 4. Observations

- 16:41:05: marketplace added, with "Sync automatically" on.
- 16:42:05: plugin added.
- Cowork task A, first message at 16:42:43, 38 s after the add:
  - Claude Code 2.1.334; `CLAUDE_CODE_ENTRYPOINT=remote_cowork`;
    `CLAUDE_CODE_REMOTE_ENVIRONMENT_TYPE=cloud_default`.
  - The `claude` process started at uptime 9.61 s, and the SessionStart hook at uptime 13.50 s.
  - All three files were present and matched their hashes when the hook ran. Hashing them took
    0.14 s.
  - Plugin folder `/root/.claude/plugins/synced/<account folder>/<plugin>`, 47164 KB, with no
    `.git`.
  - The 120 s watcher recorded no change.
- Task A resumed about three minutes later:
  - The sandbox was a new one: uptime 8.87 s at the report.
  - The hook ran with `source=resume` at uptime 1.71 s, and the files matched their hashes.
  - `/tmp` still held the first session's record.
- Cowork task B, 8 min 35 s after the add:
  - `claude` started at uptime 10.07 s, the hook at uptime 15.99 s.
  - The files matched their hashes. The plugin folder was written at the task's start.
- Claude Code on the web:
  - `CLAUDE_CODE_ENTRYPOINT=remote`.
  - `claude` started at uptime 28.28 s, the hook at uptime 59.84 s.
  - The files matched their hashes. The plugin folder was written during the session's start.
  - The host did not run the command file's `!` shell line; the model ran the report script.
- 16:56:38: plugin removed. 16:58:01: marketplace removed.

## 5. What this tells a plugin author

In a Cowork cloud task and in a Claude Code cloud session, an account plugin's files, 47 MB of
them here, were already in place and intact when its SessionStart hook ran, including in a task
started 38 s after the plugin was added. A hook did not need to wait for them.
No `.git` folder came with the plugin, so a plugin cannot rely on one.

In Claude Code on the web, a command file's `!` line was not run by the host; write a command so
that it still works when the model has to run the line itself.

## 6. What it does not show

- Files larger than 35 MB each, or plugins larger than 47 MB.
- A task started less than 38 s after the plugin was added.
- What happens when the plugin is updated, rather than added, while sessions are open.
- The Claude Code version in task B and in the Claude Code on the web session.
- Cowork tasks that run on the user's computer, and Claude Code on a user's own machine.
- Marketplaces with "Sync automatically" off, and uploaded plugins.
- One account and one run only.
