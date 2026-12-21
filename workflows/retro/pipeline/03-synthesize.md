# Phase 3: Synthesize

Two tracks read the same summaries with different goals, each in its own subagent so neither shapes the other:

| Track | Goal | File | Output | Per run |
|-------|------|------|--------|---------|
| **Inefficiencies** | Remove friction the threads show now: corrections, retries, waiting, manual steps | `03a-inefficiencies.md` | Suggestions (`S-…`), auto-applied when high confidence | as many as the evidence supports, usually 0–5 |
| **Feedback loops** | Build mechanisms that catch misses earlier next time and improve outcomes over the long term | `03b-feedback-loops.md` | Opportunities (`O-…`), never auto-applied | 0–3 |

## 1. Hand off

Write every THREAD-SUMMARY block from phase 2 to `$TMPDIR/retro-summaries.md`, preceded by the run's header: window, threads reviewed by project, and the Bedrock skip count. Copy `$RETRO_HOME/state.json` to `$TMPDIR/retro-state.json` so neither track reads a file the parent is about to write.

Start both subagents **together in the foreground** (RUNTIME.md, Subagents), top tier, `general-purpose`. Each prompt carries only:

- its track file, to read first (`${GREYBEARD_ROOT}/workflows/retro/pipeline/03a-inefficiencies.md` or `03b-feedback-loops.md`)
- the summaries file, the state copy, `$RETRO_HOME`, and the list of `environmentPath`s from phase 1
- the templates it returns in (`templates/SUGGESTION.md` or `templates/OPPORTUNITY.md`)
- that it is read-only: it may read logs and files, and must not write to `$RETRO_HOME` or any repo

Do not tell either track what the other is looking for beyond what its file says. If your agent has no subagents, run 3a then 3b yourself in separate sections, finishing 3a's output before reading 3b (RUNTIME.md).

## 2. Merge

When both return:

1. **Ids.** Assign `S-YYYYMMDD-n` to suggestions and `O-YYYYMMDD-n` to opportunities, `n` continuing from the highest id of that prefix already used today in `state.json`.
2. **Overlap.** When an opportunity and a suggestion share evidence threads or a cause, keep both and mark them `complements`: the suggestion fixes what happened, the opportunity catches the next one. When an opportunity is only a larger restatement of a suggestion (no new signal, no new place it feeds back), drop the opportunity and add its one line to the suggestion's Before you decide.
3. **Cap.** More than three opportunities back from 3b means the track ignored its brief: keep the three with the highest payoff and move the rest to observations.
4. **Themes.** Themes come from the inefficiency track. Opportunities stand alone in the report.

Then refresh the voice examples (§ 3). Auto-apply (`05-apply.md`) runs after that, over suggestions only.

## 3. Refresh interactive voice examples

On a normal retro (not `--report-only`), read `## Interactive` pair entries in `$GREYBEARD_DATA/output/code-review/*/runs/` with a `posted_at` within the retro window. Select only complete pairs free of PHI and test-data values whose draft differs from posted text; exclude factual corrections and pairs where the reason for the edit is unclear. A `post as nit` action is eligible only when the sole change is the nit prefix; exclude it if any other unexplained text change occurred. For each final kind (`failure`, `nit`, `blocking`), select up to three latest examples by `posted_at`, breaking ties by URL. Preserve existing examples for a kind if no eligible new pair exists. Write or update `$GREYBEARD_DATA/overlays/code-review/interactive-voice-examples.md`, replacing only that kind’s examples with concise draft → posted excerpts and the source comment URL. Keep these internal examples in the private data repo, never in the public workflow repo. If at least one kind changes, commit the overlay with `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "retro: refresh interactive voice examples" overlays/code-review/interactive-voice-examples.md`; if the commit or push fails, report it. Never infer a preference from an unchanged post or promote unverified factual edits into voice guidance. Exclude test-data values and PHI from excerpts too. Do not refresh during `--report-only`.
