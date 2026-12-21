# Review Run Record

The audit record for one plain `review` run. Written once, at step 11, to `$GREYBEARD_DATA/output/code-review/{repo}/runs/{YYYY-MM-DD}-{pr{n} | branch}.md`. In `--interactive` mode the draft-and-post loop appends to it.

The report is what the author reads and it lives in the thread. This file is what a later conversation reads when a finding was missed, demoted, or dropped and someone wants to know why, without reconstructing the review from a transcript. It mirrors `${GREYBEARD_ROOT}/workflows/review-fix/templates/FIX-RUN-RECORD.md`.

## Shape

````markdown
# Review Run — {repo} {#pr | branch}

**Repo:** {repo}
**Branch:** {branch}
**PR:** {url | none}
**HEAD SHA:** {sha}
**Base:** origin/main @ {sha}
**Run:** {ISO timestamp}
**Mode:** plain | interactive
**Scope:** full | {sha}..HEAD ({reason line from scripts/review-scope.sh})
**Lenses:** {LENS-A}, {LENS-B}, ... ({N})
**Agents:** {one per lens | {group}: LENS-A, LENS-B; {group}: LENS-C, … }
**Skipped lenses:** {LENS (reason), … | none}
**Overlays:** {overlay lens and context file names | none}
**Context files:** {context/FOO.md, repo CLAUDE.md paths read in step 4b, or "none"}
**Saturation:** {the lines after the bars of the step 3b gauge, joined: "Over the limit: …" or "Within every limit.", then "Usual pace is past the pinned limit: …" when printed; or "No limits yet: …" | not available}

## Findings

One row per finding raised in steps 5–6, before any filtering. Numbers match the report where the finding survived.

| # | Lens | Finding (one line) | file:line | Outcome | Why |
|---|------|--------------------|-----------|---------|-----|
| 1 | {LENS} | {consequence, one line} | {file:line} | kept | {one line} |
| 2 | {LENS} | {...} | {file:line} | demoted to nit | {one line} |
| – | {LENS} | {...} | {file:line} | dropped (8) | {fact-check: what did not hold} |
| – | {LENS} | {...} | {file:line} | dropped (8b) | {falsifier found: what recovers the user / which rule governs} |
| – | {LENS} | {...} | {file:line} | pre-existing | {why the branch did not make it newly reachable} |

Outcome vocabulary is fixed: `kept`, `demoted to nit`, `promoted` (nit raised to failure), `dropped (8)`, `dropped (8b)`, `pre-existing`, `carried` (a scoped review met a finding an earlier run record for the branch already raised; cite that record).

## Falsifiers

For each finding that survived step 8, the fact that would have made it false and whether it was tested.

- #1: {falsifier} — searched {where}, not found
- #2: {falsifier} — could not test ({why: needs runtime, other repo not cloned, ...})
- #3: {falsifier} — pending console check ({environment}); result: {counts} → {kept | dropped (8b)}

## Re-ranking

{Findings whose rank changed because a shared premise was dropped in 8b, or "none".}

## Cross-Repo

{clean | {repo}: {what was checked, what was found} | skipped ({why})}

## Tally

✅ {N} passed   ❌ {N} failed   ⚠️ {N} nits   · {N} pre-existing

## Interactive
{Only in --interactive mode. Appended as the loop runs.}

- #1 posted — {html_url}
- #1 pair — kind: {failure | nit | blocking}; posted_at: {ISO 8601 UTC}; url: {html_url}; edit_reason: {user-stated reason | post as nit | unknown}
  draft:
  ```text
  {exact first presented draft}
  ```
  posted:
  ```text
  {exact GitHub readback}
  ```
- #2 dropped by user — {reason, one line}
- #3 reclassified pre-existing after author reply — {what the recovery path was}

## Decisions
{Appended whenever a kept finding is settled without a fix (the human answers it, or implement takes its own recommendation) and whenever a nit is left unfixed.}

- #2 accepted by human — {why, one line}
- #4 not a bug by agent — {what makes it safe}
- #5 follow-up PROD-123 by human — {what the ticket covers}
- #7 left by agent — {why the nit is not worth the change}
````

## Notes

- For each pair, use a fence longer than any backtick run inside either body; the fences shown are examples. Preserve the exact text inside.

- **One file per run, never rewritten.** A second review of the same branch on the same day gets a `-2` suffix. The git history of the branch between runs is part of the record.
- **Every raised finding is listed, not just the survivors.** The dropped and demoted rows are the reason this file exists. A retro on a missed finding starts by checking whether a lens saw it and what step 8 or 8b did with it.
- **PHI-free.** No member identifiers, no test-data values, no PR description text. Findings are described the way the report describes them.
- **A kept finding or nit stays open until something closes it.** A later commit touching its files, a `## Decisions` line, an interactive post or user drop, or a later round dropping it. `scripts/open-findings.py` lists the rest and the push hook warns about them. A decision is one line: `- #N {accepted | not a bug | left | follow-up <ticket>} by {human | agent} — why`; `left` is for a nit. Append it to the record that raised the finding; it is the one exception to never rewriting a record.
- **`deferred` is not in the vocabulary.** A finding the author should decide on is `kept`; it reaches the report (or `review-fix` triage as `ask-user`). Anything else is one of the drops, with the fact that killed it.
- **A cost-based `Why` is a formula.** Name N and write the cost in it (`N + N² vendor calls per launch, N = roster size`). A phrase like "one-time cost per item" cannot be checked and has hidden a quadratic fan-out before.
- **Written on every invocation**, including each round inside `review-fix` and the review inside `implement`. The fix-run record points at these files; it does not replace them.
- **Depth stays out.** One line per finding and one line per reason. The call path and full fix live in the thread, same as `REPORT-FORMAT.md`.
