---
name: code-review
description: >-
  Review code changes against technical lenses and team-specific context. Use
  when the user says "review", "review this PR", "code review", "run the
  lenses", or gives a GitHub PR URL / branch + repo to review. Evaluates the
  diff against security, performance, React, TypeScript, data, and architecture
  lenses, fact-checks findings in the repo, and reports an impact-first
  pass/fail tally with numbered failures, one-line nits, and a pre-existing
  section. Also covers cross-repo breaking-change analysis at integration
  points. Pass `--fix` (or "fix this branch", "auto-fix mode", "review and
  fix") to additionally classify findings, auto-apply the safe ones, commit
  them, and loop re-reviews until clean — routes to the review-fix workflow.
  Pass `--interactive` (or "interactive review", "walk through findings",
  "draft comments one by one") to print the report then walk failures 1-by-1,
  drafting a PR comment in the user's voice and posting to GitHub on approval.
  Pass `--calibrate <PR URL>` (or "calibrate the review", "what did the review
  miss on this PR", "compare the review to the human comments") after a PR
  with human review has merged to bucket every human review thread as caught,
  found late, misjudged, or never raised against the run records and append
  to the repo's calibration ledger. Pass `--backtest` (or "backtest the
  review", "run the golden set", "eval the review", "did this lens change make
  it worse") to replay the review on past PRs with known bugs and score how
  many it catches against the accepted baseline; `--lens LENS` replays one
  lens.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Code Review

Multi-stage review of a GitHub PR (or branch) against generalized technical
lenses and repo-specific context.

**Trigger:** `review <github PR URL>` or `review <branch-name> in <repo-name>`.

**Modes:**
- `review --fix` — auto-fix loop. Run `${CLAUDE_PLUGIN_ROOT}/workflows/review-fix/AGENTS.md` instead of the plain pipeline below.
- `review --since <sha>` — scoped re-review of `<sha>..HEAD`, with the rest of the branch as read-only context. See the `--since` section of the workflow file.
- `review --interactive` — print the report, then walk failures 1-by-1 drafting PR comments in the user's voice, posting to GitHub only on approval. Same pipeline as plain `review`; the interactive loop runs after the report.
- `review --calibrate <PR URL>` — no evaluation. Fetch the human review threads and the branch's run records, bucket each thread (caught / found late / misjudged / never raised / not a miss), flag unreviewed pushes, append to `$GREYBEARD_DATA/output/code-review/{repo}/calibration.md`, and print proposals for lenses or context when the ledger shows a repeat. Section `--calibrate` in the workflow AGENTS.md.

**Run (plain review):** execute `${CLAUDE_PLUGIN_ROOT}/workflows/code-review/AGENTS.md`.

That file holds the full pipeline: resolve the input, diff against `origin/main`,
evaluate against `${CLAUDE_PLUGIN_ROOT}/workflows/code-review/lenses/` and
`context/`, fact-check (determining pre-existing findings centrally), cross-repo
analysis, and report per
`${CLAUDE_PLUGIN_ROOT}/workflows/code-review/templates/REPORT-FORMAT.md`.

Target repos live under `$GREYBEARD_DATA/sources/{repo}/` (default
`~/.greybeard-data/`). See the root `CLAUDE.md` for the data-directory
convention.
