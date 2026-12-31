# Knowledge retro (`retro knowledge`)

A nightly, hands-off retro over one flow: knowledge extraction, answer runs, the broker, the index and `/ask`. It finds small improvements and ships them itself. No walkthrough, no questions, nobody waiting. It also reviews its own process.

The nightly answer run starts it in its own thread as its last step (`workflows/knowledge-extraction/runs/nightly.md`), so it reads that night's run while it's fresh. It can also be run by hand.

It is a mode of this workflow, not a copy of it. State, changelog, backlog, reports and rollback have the retro's own shapes (`templates/STATE.md`, `pipeline/04-report.md`, `pipeline/05-apply.md`), kept in their own folder. Where this file differs from `pipeline/`, this file wins for this mode.

```
retro knowledge                 # judge changes a week old, then apply up to the cap
retro knowledge --report-only   # report and fence decisions; changes nothing
```

Below, `$FENCE` is `python3 ${GREYBEARD_ROOT}/workflows/retro/scripts/knowledge-fence.py`, `$DATA` is `$GREYBEARD_DATA`, `$KR` is `$RETRO_HOME/knowledge`, and `$STATE` is `$KR/state.json`.

## Files and ownership

Everything this mode records lives in `$KR`, apart from the daily retro's files one level up:

```
$RETRO_HOME/knowledge/
├── state.json          # templates/STATE.md, Knowledge mode
├── CHANGELOG.md
├── BACKLOG.md          # For Devin, under Open
├── reports/YYYY-MM-DD.md
├── index-eval.jsonl    # hit@3 at each gate
└── queue/              # written by the daily retro, one file per suggestion; handled ones move to queue/done/
```

**The knowledge flow** is: `workflows/knowledge-extraction/`, `workflows/ask/`, `skills/ask/`, this file, `lenses/knowledge/`, `templates/KNOWLEDGE-REPORT.md`, `$DATA/output/knowledge-extraction/` and `$DATA/overlays/knowledge-sources.md`. A suggestion that targets any of it belongs to this mode: the daily retro queues it and never applies it (`AGENTS.md`, Two retros).

<!-- fence: frozen -->
## Guardrails

These hold in every run. The retro may never change this section, the other marked sections, or `scripts/`.

- **Skip if busy.** Before anything else, run `$FENCE wait-idle` as a background command and wait for it. It waits up to 2 hours while any `[knowledge]` run is active, the answer run that started it included. Exit 3 means skip this run: record a `skipped` run, say so, and stop. `--report-only` doesn't wait.
- **At most 2 changes a night**, and only ones worth making; none is a fine night. Changes to the retro itself count. `$FENCE budget --state $STATE` says how many are left.
- **One change, one path-scoped commit**, with its rollback recorded in state and the changelog.
- **The fence decides.** `$FENCE check` allows or refuses every file and line. A refusal is final: don't reword to get past it, don't split the change to hide it, and don't edit by another route. It goes under **For Devin**.
- **The gate runs before every commit** and must pass: `$FENCE gate` (fence, cap, every suite in `workflows/*/scripts/test`, the public-text check or `phi-lint`, and index hit@3 no lower than before the change). Never `--no-verify`.
- **Never push** the public greybeard repo. Its commits stay local; the runs read the local checkout.
- **Nothing outward:** no tracker, chat or PR posts, no automation or settings changes, no production reads, and Bedrock threads are never read.
- **PHI-free.** Reports, state and changes describe situations, never a person, a record ID or a value.
- **Two retros never edit the same files.** This mode writes only the knowledge flow, through the fence, and `$RETRO_HOME/knowledge/`. It never touches the daily retro's state, changelog, backlog or reports.
<!-- /fence -->

## Window

From `knowledgeLastRunAt` in `$STATE` to now; 7 days when it is missing; capped at 14. `--days N` and `--since` work as in `pipeline/01-gather.md`. Never touch `lastRunAt` or `reviewedThreadIds`; they belong to the daily retro.

Set the thread title to `Knowledge retro · YYYY-MM-DD`.

## Gather

| Input | How |
|-------|-----|
| Knowledge runs | `bb thread list --json --include-archived --limit 1000`: threads with `[knowledge]` in `title` or `titleFallback`, updated in the window. Drop `providerId` `acp-claude-bedrock` before reading anything, and give only their count |
| Answer-run reports | Each run's final message (`bb thread output <id>`): verdicts, demotions, errors, time per question |
| Attempts | `$DATA/output/knowledge-extraction/<repo>/question-attempts.json`: outcome, `settled_by`, `sources_tried` |
| Run log | `$DATA/output/knowledge-extraction/answer-runs.json`: verdicts, demoted, refusals, broker on or off |
| Scores | `$DATA/output/knowledge-extraction/quality.jsonl` |
| Broker queues | `question-queue.py queued` (size and age), or the `broker-queue/` folders |
| Kill switch | `question-queue.py paused`, and `.answer-paused` under `output/knowledge-extraction/` |
| Index eval | `knowledge.py eval --json`. Keep the hit count: it is the gate's `--baseline-hits` |
| Scorecard | `$DATA/output/knowledge-extraction/scorecard.md` |
| Queue from the daily retro | `$KR/queue/*.md` |
| Recent reports | `$KR/reports/` from the last 7 days: their **Not yet easy wins**, so a pattern one night saw counts when it comes back |
| Own record | `$STATE`, `$KR/CHANGELOG.md`, `$KR/BACKLOG.md`, and `$FENCE history --state $STATE --lenses ${GREYBEARD_ROOT}/workflows/retro/lenses/knowledge` |

An input that doesn't exist yet is reported as missing, not guessed at.

## Summarize

As `pipeline/02-summarize.md` (one `retro-summarizer` subagent per thread, all in the foreground), with two differences: the lenses are `lenses/knowledge/*.md` (not its `AGENTS.md`) plus `$RETRO_HOME/lenses/knowledge/*.md`, and only the threads above are read.

## Judge changes a week old

Do this before looking for new ones. For each `mode: knowledge` change in `$STATE` that is `accepted`, was applied at least 7 days ago, and has `judgement` `pending` or `too-early`:

```bash
$FENCE compare --metric <its metric> --changed <appliedOn> [--repo-name <repo>] --state $STATE --evals $KR/index-eval.jsonl
```

Record the verdict as `judgement` (`too early` is stored as `too-early`). The verdict is the script's; don't argue with it.

<!-- fence: frozen -->
**Auto-rollback.** On `worse`, roll it back without asking:

1. `git -C <repo> revert --no-commit <sha>`. A conflict: `git -C <repo> revert --abort` and list it under **For Devin**.
2. `$FENCE gate --repo <repo> --state $STATE --baseline-hits <n> --rollback <sha>` (add `--paths` in the data repo). It allows only an exact restore of a commit this retro recorded, and doesn't count against the cap.
3. Commit (`Roll back {id}: {metric} got worse`), set `status: rolled-back` with the two numbers in `reason`, and add the changelog line.

A rolled-back change is not proposed again without new evidence that answers why it got worse.

`same`, `better` and `too-early` stay. After four weeks of `too-early`, stop judging it.
<!-- /fence -->

## Find easy wins

Cluster the lens lines the way `pipeline/03a-inefficiencies.md` steps 1 to 4 do, then keep a candidate only when all of these hold:

- **Evidence from at least two runs**, verified against the log or the file. One bad night is an observation; it goes under **Not yet easy wins**, and the next nights' retros read it from the report.
- A fix that is small, local, and reversible with one revert.
- A metric the script can compare: `demotion-rate`, `answers-per-attempt`, `quality:<score>`, `hit-at-3`. Data hygiene (a duplicate ID, a stale tally, a duplicate term) moves none of them: record `metric: none` and `judgement: none`, which is never compared and doesn't count toward `held-and-improved`.
- No open choice. A change that needs a decision goes under **For Devin**.
- It isn't a change already rolled back.

Ask `$FENCE check --proposed <paths>` about each one and print the decision with it. A queued suggestion is a candidate like any other and meets the same bar, its own evidence counting as one run. Move its file to `queue/done/` once it is applied or listed under **For Devin**; one short of evidence stays queued for four weeks.

Number changes `K-YYYYMMDD-n`, so they can't collide with the daily retro's `S-` ids.

No candidate is a fine result: say which lenses came up empty or short of two runs.

## Look at the retro itself

Apply the `SELF-PROCESS` lens to the retro's own record: its lenses, what it gathers, which metric it picks and how it reads a verdict, and its report (`templates/KNOWLEDGE-REPORT.md`). A change to those is a **self change**: same fence, same gate, same cap, `self: true` in state, `self` in the changelog, judged a week later with the metric `held-and-improved` (the share of the retro's other changes that held and improved their target).

A proposal that touches the guardrails, the cap, the auto-rollback rule, the never-push rule, the skip-if-busy check, or the fence script goes under **For Devin**, never into a commit.

<!-- fence: frozen -->
## Apply

Highest value first, while `$FENCE budget` leaves room. A public change needs `${GREYBEARD_ROOT}` to be a git checkout on `main` with no uncommitted work under `workflows/` or `scripts/`; otherwise it goes under **For Devin**. Never switch branches, stash or reset there.

For each change:

1. Take the baseline: `knowledge.py eval --json`.
2. Make the edit. A parser or heuristic fix adds its test first and sees it fail.
3. Public repo: `git -C ${GREYBEARD_ROOT} add -- <paths>`, then
   `$FENCE gate --repo ${GREYBEARD_ROOT} --state $STATE --baseline-hits <n> --evals $KR/index-eval.jsonl`.
   Data repo: the same gate with `--repo $DATA --paths <paths>`. It runs every suite, so give it a 10-minute timeout.
4. Passed: public, `git commit -m "{id}: {summary}" -- <paths>`; data, `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "{id}: {summary}" <paths>`.
   Refused or failed: put back only the files this change edited, and list it under **For Devin** with what the gate printed.
5. Record it in `$STATE` before starting the next, so the cap is right.
<!-- /fence -->

## Record

Per change, in `$STATE` (`templates/STATE.md`, Knowledge mode): `mode: "knowledge"`, `appliedOn`, `metric`, `judgement: "pending"`, `self`, `status`, `commits`, `rollback`.

Per run, append to `knowledgeRuns`: `date`, `result` (`changed`, `no easy wins`, `skipped`), `lensesWithFindings`. Set `knowledgeLastRunAt`.

In `$KR/CHANGELOG.md`, newest first: `- **{id}** [knowledge]{ self} {target}: {what changed}. Metric {metric}. {repo sha}.`

**For Devin** items also get a line under **Open** in `$KR/BACKLOG.md`, once.

## Report

Write `$KR/reports/YYYY-MM-DD.md` per `templates/KNOWLEDGE-REPORT.md`. Commit `$KR` alone, path-scoped, and push, as `pipeline/04-report.md` does for the whole folder. The final message is the report's summary and a link.

**`--report-only`** gathers, summarizes, compares and proposes, then writes the report. It edits nothing, rolls nothing back, updates no state, changelog or backlog, and commits nothing, the report included.
