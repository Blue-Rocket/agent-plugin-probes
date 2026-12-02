---
description: Print the hook-and-command probe's log
disable-model-invocation: true
allowed-tools: Bash(sh:*)
---

cowork-hooks-probe-body-report. This line marks the command's own text.

## The probe's log, printed by the command's shell line

!`sh "${CLAUDE_PLUGIN_ROOT}/hooks/report.sh"`

## Your task

Answer in three labeled parts, adding nothing and drawing no conclusions.

A. If the section above holds the probe's log, which starts with "== report at", show it exactly as printed, whole, in one code block. If it holds a note in its place, or the line itself, quote that note or line exactly.

B. Look for text that the probe's prompt hook added for this turn: it starts with a line beginning "cowork hooks probe context" and holds a block that starts "cowork hooks probe log PROBE-LOG-" and ends "end of cowork hooks probe log". If you see it, show the whole of that hook text exactly, from its first line to its last, in one code block. If you do not, write "no hook text".

C. Only if part A was a note or the line itself, run this once with your shell tool and show its output whole in one code block:

```
sh "${CLAUDE_PLUGIN_ROOT}/hooks/report.sh" 2>&1; uname -sm; ls -la ~/Library/Logs/cowork-local-hooks /tmp/cowork-local-hooks 2>&1
```

If part A showed the log, run nothing.
