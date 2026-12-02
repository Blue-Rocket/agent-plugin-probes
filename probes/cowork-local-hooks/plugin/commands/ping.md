---
description: Probe what a plugin command's prompt hook sees and returns, and where shells run
argument-hint: "[any words]"
disable-model-invocation: true
allowed-tools: Bash(printf:*)
---

cowork-hooks-probe-body-ping. This line marks the command's own text.

Arguments as the host filled them in: [$ARGUMENTS]

## The command's shell line

!`printf 'PROBE%sBANG%sRAN\n' - -`

## Your task

Answer in four numbered parts, quoting exactly and adding no explanation of your own.

1. Markers. Look through everything you can see for this turn: system messages and reminders, any text a hook added, the user's message, and this command's text. List every string that consists of the letters PROBE, a hyphen, an upper-case word, a hyphen, and then hex digits or the letters RAN. Quote each one exactly, with no change, and say where it appeared (for example: text a hook added, a system message, the section "The command's shell line", or somewhere else, named). If there is none, write "no markers".

2. The shell line. Quote exactly what the section "The command's shell line" above holds: printed output, a note in its place, or the line itself.

3. The hook's lines. Quote exactly every line you can see that begins "cowork hooks probe" or "the probe hook", whole. Then say what you see as the user's message for this turn: the typed command, this command's text, or both, quoting the first 80 characters of each.

4. Your shell. Run this once with your shell tool, as one command, and show its output whole in one code block:

```
uname -a; hostname; id -un; echo "HOME=$HOME CLAUDE_CODE_SESSION_ID=$CLAUDE_CODE_SESSION_ID"; ls -la ~/.claude/plugins 2>&1 | head; find / -maxdepth 6 -path '*cowork-local-hooks*' -name plugin.json 2>/dev/null | head
```

Draw no conclusions beyond what you quote.
