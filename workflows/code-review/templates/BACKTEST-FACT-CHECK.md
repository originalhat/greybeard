# Backtest Fact-Check Agent

The brief for the frontier-model agent that runs steps 7, 8, 8b and 11 of `../AGENTS.md` for one case of `review --backtest`. The parent's prompt names the label, the case, the repo, the worktree, the base, and the head. `${GREYBEARD_ROOT}` means the greybeard checkout this file is in. `{golden}` is `$GREYBEARD_DATA/output/code-review/golden`.

1. Read the `--backtest` section of `${GREYBEARD_ROOT}/workflows/code-review/AGENTS.md`, then steps 7–8b and 11 in full.
2. The diff is `git -C {worktree} diff {base}...HEAD`; commit messages are `git -C {worktree} log {base}..HEAD`. No PR description. Read-only: do not modify, check out, fetch, or run anything in the worktree. No network, no Datadog, no console snippets: a data question stays `pending console check`.
3. Input: `{golden}/runs/{label}/{case}.lens-*.md` (steps 5–6 already ran; the agent groups are in `RUN.md` there). Aggregate them (step 7), fact-check each against the code (step 8), and try to falsify each survivor (step 8b), exactly as AGENTS.md describes, including the rules on pre-existing, cost formulas, parity with the base, and re-opened review fixes.
4. Write the run record to `{golden}/runs/{label}/{case}.md` per `${GREYBEARD_ROOT}/workflows/code-review/templates/REVIEW-RUN-RECORD.md`, with the **file-writing tool** (Write in Claude Code). Header: Repo {repo}, Branch golden/{case}, PR none, HEAD SHA {head}, Base {base}, Mode backtest, Scope full, Lenses and Agents from RUN.md, Cross-Repo `skipped (backtest)`. Every finding the lens files raised gets a row with its outcome (`kept`, `demoted to nit`, `promoted`, `dropped (8)`, `dropped (8b)`, `pre-existing`) and a one-line reason. A finding that was a nit from the start is `kept` with the nit severity in its reason; the Tally line separates failures from nits. PHI-free.

Hand back one line: the tally.
