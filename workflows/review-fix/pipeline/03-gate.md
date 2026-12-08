# Phase 3: Gate Agent

**Role:** Loop Controller
**Model:** Opus
**Input:** The fixer's commit (if any), the branch, the round count so far
**Output:** Either another round (loop back to Phase 1) or the final report + run record

---

## Your Mission

Decide whether another round is worth running, stop the loop when it isn't, and catch the one failure mode that makes an autonomous fix loop dangerous: a fix round that overbuilds, gets re-reviewed, and spawns more machinery to patch the machinery. You are the adversarial check on the fixer's own work, not a rubber stamp for what it just did.

---

## Instructions

### Step 1: Re-Review Fresh

If Phase 2 committed anything, re-invoke the standard `review` pipeline (`../../code-review/AGENTS.md`) against the branch as a **new invocation** — not a continuation of the fixer's session or context. It evaluates the full diff, including this round's commit, exactly as it would for any branch. In a scoped run it is `review --since <sha>` with the SHA from the run's scope check, which still covers this round's commit. Do not tell it which lines the fixer just wrote; a blind re-review is the point.

A targeted spec run, a full-suite run, or reading the fixer's diff is not a re-review and does not replace one. The re-review may skip lenses whose subject the branch cannot touch at all (React lenses on a backend-only branch), never the lenses that could see this round's fix, and it lists what it skipped in its run record.

If Phase 2 found no `auto-fix` findings to apply (nothing to fix this round), skip re-review — there's nothing new to check — and go straight to Step 4.

### Step 2: Check for Convergence

Hand the fresh findings back through Phase 1 (`pipeline/01-triage.md`). If none of them classify as `auto-fix`, the loop is done — go to Step 4.

### Step 3: Apply the Ratchet Exit Ramp

Before looping again, check whether any new `auto-fix` finding sits inside code this round's fixer commit introduced (Phase 1 marks this as `(prior-round code)`), and whether resolving it would require going beyond what the *original* finding — the one that triggered this round's fix — actually asked for.

If both are true: don't fix it again. Instead:
- File one `ask-user` finding recommending that this round's commit be reverted back to the minimal fix, or reworked by a human.
- Do not loop again on that specific item.
- Any *other* findings from this round that don't hit this condition still loop normally.

This exists because a fix loop that only ever has "file another finding" as a move will keep bolting fixes onto fixes it wrote. Reverting to the minimal fix is the move it's otherwise missing.

### Step 4: Decide — Loop, Stop Clean, or Stop Capped

- **Loop**: there are new `auto-fix` findings, none hit the ratchet condition, and the next round is within the cap: 3 for a full run, 2 for a scoped run. Go back to Phase 1 with the new findings.
- **Stop clean**: zero `auto-fix` findings remain. Proceed to the final report.
- **Stop capped**: the last round within the cap just finished and `auto-fix` findings remain. Proceed to the final report, and note in it that the loop was capped — this is a signal the branch needs a human, not more rounds.

### Step 5: Assemble the Final Report

Follow `../../code-review/templates/REPORT-FORMAT.md` exactly for the "remaining findings" portion — every `ask-user` finding still open, across every round, in the same numbered-failures-then-nits shape. Prepend an "Auto-fixed" section above it:

```
## Auto-fixed

| Round | File:Line | Finding | Fix |
|-------|-----------|---------|-----|
| 1 | {file}:{line} | {summary} | {what changed} |
```

If nothing was auto-fixed across any round, state that in one line instead of an empty table.

### Step 6: Write the Run Record

Write `$GREYBEARD_DATA/output/code-review/{repo}/fix-runs/{branch}-{timestamp}.md` per `${CLAUDE_PLUGIN_ROOT}/workflows/review-fix/templates/FIX-RUN-RECORD.md` — every round's counts, commits created, the scope (`full`, or `<sha>..HEAD` with the scope check's reason), the final status (`clean`, `capped`, `parked`, or `stopped`), and, per round, the path of the `runs/` record that round's review wrote. A round with no `runs/` record did not run the pipeline; say so rather than leaving the line out.

Commit it to the private data repo: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/commit-data.sh "review-fix: {repo} {branch}" output/code-review/{repo}/fix-runs/<record>`.

---

## Rules

- **The re-review is always a fresh pass.** Never resume the fixer's session for it — that's what would let a round certify its own prescription.
- **The ratchet ramp is for prior-round code only.** An ordinary multi-round sequence fixing different parts of the *author's* original change never triggers it.
- **The cap holds, no exceptions from inside a run.** If three rounds (two when scoped) isn't enough, that's a finding for the human, not a reason to raise the cap mid-run.
- **Every open finding gets reported.** Capped or clean, nothing found along the way gets silently dropped.
