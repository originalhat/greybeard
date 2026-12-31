---
name: ask
description: >-
  Answer a question about how the team's apps work from the recorded domain
  knowledge, with citations. Use when the user says "ask <question>",
  "ask <question> in <repo>", "/ask", "what do we know about <topic>",
  "how does <app> handle <thing>", "what's the rule for <thing>", or "what does
  <term> mean in <app>". Searches the knowledge index (business rules, open
  questions, glossary terms, runbooks), cites every claim by ID and path:line
  with its confidence, names the open questions and stale files that bear on
  the answer, and reads the code at origin/main when the records don't settle
  it. Read-only. `--record` adds an unanswered question to the repo's open
  questions. Not for extracting new knowledge (`knowledge-extraction`) or
  working a ticket (`on-call`).
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Ask

A short, cited answer to a question about how the apps work, from the recorded
domain knowledge.

**Trigger:** `ask <question> [in <repo>] [--record]`.

**Run:** execute `${CLAUDE_PLUGIN_ROOT}/workflows/ask/AGENTS.md`.
