---
description: Print what the outbound network probe recorded
disable-model-invocation: true
allowed-tools: Bash(sh:*)
---

## What the probe recorded

!`sh "${CLAUDE_PLUGIN_ROOT}/hooks/report.sh"`

## If the output above is missing

If the section above shows a note in place of the probe's output, such as one saying that a shell command was not run or was disabled, or shows the command line itself, the host did not run it. Run this yourself with the Bash tool, once, and take what it prints as that section's output:

```
sh "${CLAUDE_PLUGIN_ROOT}/hooks/report.sh"
```

If that fails because the path is empty or wrong, run this instead, once:

```
sh "$(find "$HOME/.claude/plugins" -path '*sandbox-outbound-network*' -name report.sh 2>/dev/null | head -1)"
```

If the section above shows the probe's output, run nothing.

## Your task

Show the user the probe's output exactly as printed, whole, in one code block. Add nothing and draw no conclusions.
