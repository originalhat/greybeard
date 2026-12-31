---
name: retro
description: >-
  Retrospective on how the agent has been working. Reads the bb threads since
  the last run, quantifies recurring friction (corrections, steers, retries,
  tool failures, time lost), and proposes improvements with their before and
  after impact, ranked on a value by confidence 2x2, each fixed at the most
  deterministic rung. A separate track proposes up to three feedback loops per
  run. High-confidence suggestions are applied automatically, each with a
  rollback; the rest wait for approval. Use when the user says "retro",
  "/retro", "retrospective", "what should we improve", "review recent threads",
  when a scheduled automation runs it, or "retro --ooo" / "I'm out of office"
  for an autonomous run. Verbs: retro (run), retro walkthrough, retro apply
  <ids>, retro reject <ids>, retro rollback <ids>, retro status, and "retro
  knowledge" (the nightly hands-off retro over knowledge extraction, answer
  runs, the broker, the index and ask). Needs the bb CLI.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Retro

A retrospective over recent agent threads with two independent tracks:
inefficiencies, turned into versioned improvements (high-confidence ones
applied and reported, the rest approved one at a time), and up to three
feedback-loop opportunities per run, each a miss plus the loop that would
catch the next one, approved into a design note and a line in the retro backlog.

**Trigger:** `retro` runs a retrospective over everything since the last run
(first run: 24 hours; `--days N` or `--since YYYY-MM-DD` to widen, capped at
14 days), applies the high-confidence suggestions itself (local, checkable,
one-step rollback), reports them, then walks the rest one at a time for
approve / skip / change. `--report-only` applies nothing and stops at the
report. `--ooo` (out of office) runs fully autonomously: it applies what
passes a stricter bar, leaves the rest for the user, never asks, and the next
walkthrough opens with what changed while they were out. `retro walkthrough` resumes a parked walkthrough in any thread. `retro
apply S-… [S-…]` and `retro reject S-… [reason]` act on ids directly; `retro rollback S-…` undoes
an applied one. `retro
status` prints open suggestions and acceptance counts.

**Knowledge retro:** `retro knowledge [--report-only]` is a nightly, hands-off
retro over the knowledge flow only, started by the nightly answer run. It
applies its own small changes inside a scripted fence, judges them a week later and rolls back the worse ones. It
follows `${CLAUDE_PLUGIN_ROOT}/workflows/retro/KNOWLEDGE.md` instead of the
five phases, and keeps its files in `$RETRO_HOME/knowledge/`.

**Run:** execute `${CLAUDE_PLUGIN_ROOT}/workflows/retro/AGENTS.md`.

That file holds the five-phase `pipeline/` (gather → summarize → synthesize in
two tracks → report → apply), the `lenses/` that define what is measured (one file per kind
of friction; add a file to extend, or drop private ones in `$RETRO_HOME/lenses/`),
and `templates/`. State, reports, design notes, the backlog
(`BACKLOG.md`), and the changelog live in `$RETRO_HOME` (default
`$GREYBEARD_DATA/output/retro/`). If that directory is inside a git repo, every
run and every applied suggestion is committed there. Point `RETRO_HOME` at a
**private** repo; reports describe internal threads.

**Scheduled use:** a bb automation whose prompt is
`[retro] /retro` (`[retro] /retro --ooo` while the user is away) runs the retrospective daily; the `[retro]` marker keeps its
own threads out of the next window. The spawned thread is titled `Retro · YYYY-MM-DD`,
lists what it applied, and parks on the first remaining suggestion; the user
approves by replying there, or runs `retro walkthrough` anywhere.
