---
name: gb-review
description: >-
  Review code changes against technical lenses and team-specific context. Use
  when the user says "review", "review this PR", "code review", "run the
  lenses", or gives a GitHub PR URL or a branch and repo. Fact-checks
  findings, checks cross-repo breaking changes, and reports an impact-first
  pass/fail tally with numbered failures, nits and pre-existing issues.
  `--fix` ("fix this branch", "auto-fix mode", "review and fix") auto-applies
  safe fixes and re-reviews until clean, via review-fix. `--interactive`
  ("interactive review", "walk through findings", "draft comments one by one")
  drafts PR comments one at a time and posts on approval. `--calibrate <PR
  URL>` ("calibrate the review", "what did the review miss on this PR")
  compares a merged PR's human review threads with the run records.
  `--backtest` ("backtest the review", "run the golden set", "eval the
  review", "did this lens change make it worse") replays past PRs with known
  bugs and scores catches; `--lens LENS` replays one lens.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Code Review

Multi-stage review of a GitHub PR (or branch) against generalized technical
lenses and repo-specific context.

**Trigger:** `review <github PR URL>` or `review <branch-name> in <repo-name>`.

**Modes:**
- `review --fix` — auto-fix loop. Run `${CLAUDE_PLUGIN_ROOT}/workflows/review-fix/AGENTS.md` instead of the plain pipeline below.
- `review --since <sha>` — scoped re-review of `<sha>..HEAD`, with the rest of the branch as read-only context. See the `--since` section of the workflow file.
- `review --interactive --approve-if-clean` — as `--interactive`, and when the review finds nothing to ask of the PR (no failures or nits, no data check, risk not `GET A REVIEWER`), approve it with a 👍 on the reviewed commit without asking. Used by unattended launchers such as pr-watch.
- `review --interactive --unattended` — for when the person is out of office (pr-watch `--ooo`): post the comments and submit one review that says Greybeard wrote it with no human review. Leans toward approving, requests changes only for blocking defects (behavior, data loss, security), and leaves a comment-only review when the diff reaches a sharp edge or the risk check says `GET A REVIEWER`. Never asks.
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
