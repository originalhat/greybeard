# Workflows

This directory contains AI agent workflows. Each workflow is a structured pipeline for a specific task.

## Available Workflows

| Directory | Purpose |
|-----------|---------|
| `code-review/` | Technical code review against generalized lenses and repo-specific context |
| `review-fix/` | Loop-based auto-fix on top of code review — classifies findings, applies safe fixes, re-reviews until clean or parked for a human |
| `implement/` | Ticket/requirements → smallest viable design → test-first implementation → review then `validate` on one commit → one fix pass with optimistic decisions → scoped `review --fix` and re-check → one decision list → draft PR only with `--pr` → `agent-summary.md` on the Linear issue |
| `validate/` | General-purpose QA as a creative human tester: check the stated behavior, then explore at and around the change through a browser, HTTP, or a local console |
| `ask/` | Cited answers to questions about the apps from the domain knowledge index, with open questions and freshness, falling back to code at `origin/main` |
| `knowledge-extraction/` | Multi-phase pipeline to extract business logic into documentation |
| `security-testing/` | Whole-repo security vulnerability assessment with 17 lenses and 3-phase pipeline |
| `design-audit/` | Frontend design consistency assessment with living design specification |
| `improve/` | N rounds on one branch, each scouting a 2-3 file slice with the code-review lenses, growing a per-repo knowledge base (conventions, patterns, backlog), and building the best candidate through `implement`; then one validate, defects filed in Linear, one draft PR |
| `campaign/` | Large-scale refactoring campaign execution — migrations, architectural transitions, coverage sweeps |
| `on-call/` | Triage on-call tickets and build a self-improving hierarchy of runbooks plus a PHI-free audit trail |
| `retro/` | Retrospective over recent bb threads in two tracks: quantified friction → suggestions on a value by confidence 2x2 with before/after impact → high confidence auto-applied with rollback, the rest approved one at a time → committed; and up to three feedback-loop opportunities (a miss + the loop that catches the next one) → design note and optional ticket. `retro knowledge`: a nightly hands-off retro over the knowledge flow, started by the answer run, that ships and judges its own small changes inside a scripted fence |
| `tidy/` | Local cleanup after an implementation track: worktree, branch, Docker containers, images and databases, dev servers, behind a safety gate for unmerged or in-use resources |

## Workflow Conventions

Each workflow directory should contain:

```
{workflow-name}/
├── README.md           # For humans: what it does, how to run it, how it works, where output goes
├── AGENTS.md           # Workflow instructions and execution steps
├── {components}/       # Workflow-specific modules, phases, or lenses (if applicable)
└── templates/          # Output format templates (if applicable)
```

Both are optional — a workflow simple enough to run from a single file (e.g. `implement/`) can skip them.

### AGENTS.md Requirements

Every workflow AGENTS.md should include:
1. **Purpose**: What problem does this workflow solve?
2. **Inputs**: What does the workflow need to run?
3. **Outputs**: What artifacts does it produce?
4. **Execution**: Step-by-step instructions for running the workflow
5. **Components**: Description of subdirectories and their contents

Write it for any coding agent: name a model tier (fast, mid, top), never a model, and follow `RUNTIME.md` for subagents, tools and asking the user.

## Adding a New Workflow

1. Create a new directory under `${GREYBEARD_ROOT}/workflows/`
2. Add an `AGENTS.md` with the sections above, and a `README.md` for humans (value, usage, how it works, output; link to `AGENTS.md` for the rest)
3. Organize components into logical subdirectories
4. Add a matching `skills/<workflow-name>/SKILL.md` entry point (YAML frontmatter `name` + a `description` carrying the trigger words; body points at the workflow `AGENTS.md`)
5. Update the root `CLAUDE.md` routing table to list the new workflow, and add a row to the workflow table in the root `README.md`

## Shared Resources

All workflows can access:
- `$GREYBEARD_DATA/sources/` — Cloned repositories for domain knowledge (default `~/.greybeard-data/`; override with `$GREYBEARD_DATA`)
- `$GREYBEARD_DATA/output/` — Workflow output (per-workflow, per-repo)
- `${GREYBEARD_ROOT}/sketches/` — Draft ideas (read-only reference)

This repo is public; `$GREYBEARD_DATA` is a private git repo. Anything specific to a team or repo (output, private lenses and context, runbooks) goes in `$GREYBEARD_DATA`. A workflow that writes there ends its run with `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "<workflow>: <what>" <paths>`, which commits those paths and pushes. See "Public and private" in the root `CLAUDE.md`.
