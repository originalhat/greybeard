---
name: knowledge-extraction
description: >-
  Extract business logic from a codebase into living documentation. Use when
  the user says "extract knowledge from <repo>" or "catch up knowledge for
  <repo>". Runs a 5-phase pipeline — crawl, extract, research, interrogate,
  synthesize — to produce domain records, ubiquitous language, and open
  questions. Not API docs: surfaces the decisions, constraints, and rules that
  explain why the code does what it does. Aligns terminology across related
  repos at integration points. Also "harvest knowledge from <thread id>" (or
  "harvest this thread"): takes what a bb thread settled that the code can't
  show (answered open questions, reasons behind rules, corrections, terms)
  into the domain records and commits it; `tidy` runs this for each track.
  Also "harvest knowledge from ticket <key or URL>": the same from a closed
  on-call ticket and the changes it led to (PHI-approved provider only).
  Also "answer questions for <repo>" ("burn down the open questions", "work
  the question backlog"): tries a few open questions against code, history,
  trackers, production data and observability, writes back what it can cite,
  and parks the rest by who or what can settle them.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Knowledge Extraction

Multi-phase pipeline that turns a codebase into a structured, living knowledge
base of business rules.

**Trigger:** `extract knowledge from <repo-name>` / `catch up knowledge for <repo-name>` / `harvest knowledge from <thread id>… [--dry-run]` (or `--self`) / `harvest knowledge from ticket <key or URL> [--unattended]` / `answer questions for <repo-name>… [--limit N] [--dry-run] [--source-added <name>] [--scorecard]`.

A harvest runs `${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/HARVEST.md`, not the pipeline; a harvest from a ticket runs `${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/TICKET-HARVEST.md`. An answer run runs `${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/ANSWER.md`.

**Run:** execute `${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/AGENTS.md`.

That file drives the 5-phase `pipeline/` (crawler → extractor → researcher →
interrogator → synthesizer) and writes domain records, ubiquitous language,
and open questions to `$GREYBEARD_DATA/output/knowledge-extraction/{repo}/`
(default `~/.greybeard-data/`).

Other workflows read it through `workflows/knowledge-extraction/scripts/domain-context.py <repo> <files>`: the code-review `DOMAIN-KNOWLEDGE-REVIEWER` lens, improve, implement, and validate.
