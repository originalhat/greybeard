---
name: improve
description: >-
  Continuously improve an existing codebase in small, safe steps. Use when the
  user says "improve", "improve --rounds 10", "improve in <repo>", "improve
  discover", "find something to improve", "what should we clean up", "boy
  scout this repo", "improve status", "improve reject I-<n>", or "improve
  I-<n>". Each round scouts a slice of 2-3 related files (by churn, review
  findings and production hotspots) through the code-review lenses, records
  what it learned, and builds the best candidate through `implement` as
  reviewed commits on one batch branch; the run ends with one `validate`,
  defects filed in Linear, and with `--pr` one draft PR. Behavior-preserving
  by default. Flags: `--rounds N`, `--loc N`, `--focus <path>` or `--focus
  perf`, `--worktree`, `--pr`, `--no-validate`, `--no-file`, `discover
  --slices N`. Never stacks PRs, never merges.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Improve

N rounds on one branch: scout a slice, record what it taught, build the best thing in the backlog. Then validate once, file the defects, and open one draft PR.

**Trigger:** `improve [in <repo>] [--rounds N] [--loc N] [--focus <path> | --focus perf] [--worktree] [--pr] [--no-validate] [--no-file]`, `improve discover [--slices N]`, `improve I-<n> [I-<m> …]`, `improve status`, `improve reject I-<n> "<why>"`.

**Run:** execute `${CLAUDE_PLUGIN_ROOT}/workflows/improve/AGENTS.md`.

That file pulls production hotspots from Datadog APM (`pipeline/00-hotspots.md`,
`scripts/map-hotspots.sh`), makes the batch branch, then runs each round in a subagent through
`pipeline/01-slice.md` to `04-build.md` (`scripts/pick-slice.sh`, mid-tier
scouts applying `${CLAUDE_PLUGIN_ROOT}/workflows/code-review/lenses/` to the
existing code, the knowledge base in `$GREYBEARD_DATA/output/improve/{repo}/`,
`implement` with a review of only that round, `scripts/scope-gate.sh`). The
parent checks each round and steers the next through a shared brief, then
runs `pipeline/05-finish.md`: catch up with main, validate, file defects, PR.

**Commits are authorized.** Saying `improve` or `improve I-<n>` is the user's
explicit request to commit, the same as saying "commit": `implement`'s
commits, its fix commits, `review --fix` commits, and the finish's fix
commits, on the run's own `improve/<date>-batch` branch only. That satisfies a
"never commit unless I say so" rule for this branch. It does not extend to
`main`, the user's branches, or pushing, which still needs `--pr` or a `pr`
reply. Filing the run's defect tickets in Linear is authorized the same way
(`--no-file` turns it off); refactor tickets are only proposed, and filed
when the user answers `file`. `improve discover`, `improve status`,
and `improve reject` never commit or file.
