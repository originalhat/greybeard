# Answer: work down the open questions

A catch-up raises questions faster than people answer them, and many don't need a person. The code changed since, a ticket states the intent, production shows whether the state ever occurs, or the other repo holds the other half. Answer takes a few open questions, tries each against the sources below, and writes back what it found. What still needs a person leaves sharper, with the evidence attached and sorted by who to ask.

<!-- fence: frozen -->
`answer questions for <repo>… [--limit N] [--dry-run] [--source-added <name>] [--scorecard]`. The limit is per repo and defaults to 5. It is built to run unattended on a schedule: it never stops to ask, and it never posts to a tracker, chat or PR.

Speed doesn't matter; load does. Questions are researched one at a time in this thread, never by parallel subagents. When context calls for it, hand one question to one helper and wait for it before the next. One broker request is out at a time.
<!-- /fence -->

`question-queue.py`, `broker.sh`, `knowledge.py`, `phi-lint.py` and `commit-data.sh` below are greybeard's: the first three under `${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/`, the last two under `${GREYBEARD_ROOT}/scripts/`.

<!-- fence: frozen -->
## What counts as an answer

An answer cites something another person can open: a path and line at a named SHA on `origin/main`, a PR number, a ticket ID, a doc URL, a production read (the broker's saved snippet and the date), or a monitor or metric query with the date it was read. A claim with no citation is not an answer.

Questions come in two kinds, and they are held to different standards:

- **Fact:** what the code does now, whether a path is still reachable, whether the other repo's change shipped, whether a job calls this. Sources settle these.
- **Intent:** whether a behavior is intended, what it should do, who decides. Code shows what happens, not what was meant. An intent question is answered only when a ticket, PR description, design doc or code comment states the intent in words. Reasoning from how the code behaves is evidence to attach, never the answer.

Three limits on what an agent may close:

- An agent's answer is written as `answered (agent, unreviewed)`, never as an SME answer. A person's review turns it into `answered`.
- A question rated `Critical`, or whose audience is legal, compliance, security or finance, is never closed by the agent, whatever it found. Attach the evidence and park it `needs-person`: accepting that risk is a person's call.
- A likely defect is not filed anywhere. Note it in the question (`**Likely defect (agent, <date>, <severity>[, confirmed in code | confirmed in production]):** …`), list it in the report, and alert for a `critical` one (step 8).
<!-- /fence -->

## Defect severity

Rate a likely defect by what it does to people, not by the question's priority:

| Severity | When |
|---|---|
| `critical` | Happening now, and someone can be hurt: a member's safety, health information reaching someone who shouldn't see it, a legal or consent duty broken for members, or members' money |
| `high` | Happening now, and members or staff get wrong information or miss a service, beyond a handful of people. Also a critical kind of harm that isn't shown to be happening now |
| `medium` | Happening now, to a handful of people or with a workaround. Also latent, with a known trigger (a date, a pending merge, a routine failure) that would reach many |
| `low` | Latent with no known trigger, cosmetic, or noise only the team sees |

"Happening now" needs a citation: a production read (`confirmed in production`), or code at `origin/main` on a path that runs in production (`confirmed in code`). Without one, a critical kind of harm is `high`, and the broker request that would confirm it goes to the queue.

## Sources, in order

`$GREYBEARD_DATA/overlays/knowledge-sources.md` names the concrete tool behind each role, who reads it, and its limits. "Broker" means through the run's Bedrock child (`BROKER.md`), because the source may hold PHI. Never read such a source from this thread.

| Group | Source | Name | Read by | Good for |
|---|---|---|---|---|
| 1 | Code at `origin/main` | `code` | this run | Questions the code has since settled or removed |
| 1 | Git history, PR descriptions and review threads | `history` | this run | Why a value is what it is, when a gate moved |
| 2 | The product tracker | `tracker` | this run | Stated intent, decisions, acceptance criteria |
| 2 | On-call tickets | `tickets` | broker | How a rule behaves for real users, what ops asked for |
| 3 | Production data | `production` | broker | Flag states, whether a state occurs, how many records |
| 4 | Sibling repos and their records | `siblings` | this run | The other half of an integration |
| 4 | Greybeard's other records: runbooks, audit logs, the calibration ledger | `records` | this run | How a rule behaves in practice, past incidents |
| 4 | Observability and error tracking | `observability`, `errors` | broker | Whether a path runs, monitors, error rates |
| 4 | Team docs | `docs` | as the overlay says | Policy, process, vendor contracts |

Stop at the first source that settles a question. A question is parked `needs-person` only after groups 1 to 3 were tried; a source that couldn't bear on it counts as tried. In group 4, try everything connected. A source that isn't connected is skipped, and the report says so.

Read code as `git show origin/main:<path>` after a `git fetch origin` in `$GREYBEARD_DATA/sources/<repo>` (fetch only; never pull, reset, stash or clean). Record what was searched and came back empty in the question's **Evidence gathered**, so the next attempt doesn't repeat it.

<!-- fence: frozen -->
## The broker

One per run. Start it once, at the start, and keep the id and the time:

```bash
broker.sh start --budget 60
date +%s
```

The budget covers up to 40 queued requests plus 20 for this run's questions.

```bash
broker.sh ask <broker> <request-file> --timeout 9m
```

Keep `--timeout 9m`, which fits inside a foreground shell call, or run a longer ask in the background. Call `broker.sh` from the same sandbox mode every time: its budget and lock live under `$TMPDIR`. Requests are in `BROKER.md`'s format, written under `$TMPDIR` or taken from the queue, with a new id for each follow-up (`Q-BILL-011-2`).

| What happens | What the run does |
|---|---|
| Exit 0 | Use the reply, through **Check** |
| Exit 3, at `start` | Signed out. Carry on with this run's own sources and queue what needs the broker |
| Exit 3 on an `ask`, or a `failed` reply that names the sign-in | The same, for the rest of the run |
| Exit 4 | Ask once more, as a follow-up, for the same facts restated. Refused again: the question is `needs-person`, with a note that the reply was refused twice. Never write the reply, or any part of it, anywhere |
| Exit 5 | Queue the request and park the question `needs-data` |
| Exit 6 | Queue the rest |
<!-- /fence -->

### The queue

A question that needs the broker when it can't be asked gets its exact request in `output/knowledge-extraction/<repo>/broker-queue/<Q-id>.md`, and is parked `needs-data`:

```
request: Q-BILL-011
question: Q-BILL-011
queued: 2026-12-02
need: is the payee ever missing for a paid month? count by month since 2026-09
sources: production <app>
draft_snippet:
  <read-only snippet, when production data is needed>
```

<!-- fence: frozen -->
The draft follows the snippet rules in `$GREYBEARD_DATA/overlays/consoles.md`: read-only, counts, booleans, flag states and IDs only, every table and column checked against `origin/main`, and `ruby -c` clean. The queue holds questions and code, never results, and no PHI.
<!-- /fence -->

## Outcomes

| Outcome | When | What is written |
|---------|------|-----------------|
| `answered` | Citable evidence settles it, within the limits above | Status `answered (agent, unreviewed)`, the answer and its source, the domain record |
| `moot` | The code or feature the question was about is gone | Status `wont-answer (moot: <what removed it>)` |
| `partial` | Part of it is settled | Status `partially answered (agent, unreviewed)`, a dated note saying which part and what is left |
| `needs-data` | It waits on a broker lookup that couldn't run | A dated note, and the request in `broker-queue/` |
| `needs-person` | An intent question with no stated intent, or one the limits reserve for a person | The question rewritten as bounded options with the evidence, and a line in `questions-for-people.md` |
| `no-change` | Nothing new was found | A dated line in **Evidence gathered** listing what was searched |

`needs-data` only ever means the broker hasn't answered yet. Once it has, a question that is still open is `partial`, `no-change` or `needs-person`.

## PHI

Everything written lands in `$GREYBEARD_DATA`, which stays PHI-free. Follow **PHI first** in `HARVEST.md`: write the general fact, never a person, a record ID, or a production URL that names one. From observability and production, only counts, booleans, flag states and monitor names reach the records.

## Steps

<!-- fence: frozen -->
### 0. Gate

```bash
question-queue.py paused <repo>
```

Exit 1 means answer runs are paused: print the reason and stop, before the broker starts or anything is read or written. With several repos, drop the paused ones.

Also drop a repo another run is editing: `git -C "$GREYBEARD_DATA" status --porcelain` shows changes to its `open-questions.md`, `ubiquitous-language.md`, `question-attempts.json` or `domains/`. Say so in the report.

### 1. Start the broker

As in **The broker**.

### 2. Drain the queue

Only when the broker started. It comes before any new question.

```bash
question-queue.py queued
```

Take this run's repos, oldest first, one request at a time. Stop when the queue is empty, after 40 requests, or about 5h30m after the broker started: the sign-in lasts 6 hours and the run can't see when it expires.

- `closed` in the listing: something else settled the question. Move the file to `broker-queue/done/` without sending it.
- Otherwise send the file as it is. The reply goes through steps 5 to 7 like any other verdict.
- Once a reply has come back (a refused one too), move the file to `broker-queue/done/`. A request that got none stays queued.

With `--dry-run`, skip this step.
<!-- /fence -->

### 3. Pick

```bash
question-queue.py next <repo> --limit <N> [--with-parked needs-data] [--source-added <name>]
```

It lists open questions by priority, skipping those tried in the last 30 days and those parked, unless their text changed since. A batch takes at most one question only a person may close (Critical, or a legal, compliance, security or finance audience), so a night isn't spent on questions the run can't close; the rest wait for later batches. Questions the file says to answer together count as one toward the limit. Add `--with-parked needs-data` when the broker is up, and `--source-added` when the run was given one, which brings back parked questions that never tried that source. Nothing ready: say so and carry on to the next repo.

### 4. Research

One question at a time, finished before the next starts, down the **Sources** order. When only one source can settle a question (a flag's state, whether any record is in a state), go to that source first and record the others as not tried. Questions the file says to answer together, or that share a code location, are one unit.

For each, hold these notes (a helper, if used, gets the question as written, **What counts as an answer**, **Sources** and **PHI**, never edits a file, and returns only this):

```
- id: Q-BILL-011
  kind: fact | intent
  outcome: answered | moot | partial | needs-data | needs-person | no-change
  says: <the answer, or what is settled and what is left, in plain sentences>
  sources: <path:line @ sha | PR #n | ticket id | doc URL | snippet or query, date read>, one per line
  settled_by: <source name, when answered or moot>
  tried: <source names actually tried>
  searched: <what came back empty>
  record: <domain record file + rule the answer changes, and how; or "none">
  options: <for needs-person: the two or three bounded options, and who decides>
  defect: <critical | high | medium | low> · <confirmed in code | confirmed in production | unconfirmed> · <one line>; omit when there is none
```

<!-- fence: frozen -->
### 5. Check

Every `answered`, `moot` and `partial` verdict is checked before it is written:

- Open each cited source yourself. If it doesn't say what the verdict says, demote the verdict to `partial` or `no-change`.
- For a broker fact, read the snippet it saved and confirm it measures what the fact claims. Ticket facts can't be re-read here: ask the broker a follow-up when one carries the answer alone.
- An intent question answered from code behavior alone becomes `needs-person`, with the behavior kept as evidence.
- Apply the three limits in **What counts as an answer**.
- Rate each defect against **Defect severity**. A `critical` without its "happening now" citation becomes `high`.
- Check every block against **PHI**.

Count the verdicts, and how many of them this step demoted.
<!-- /fence -->

### 6. Apply and park

Edit each question in the file's existing format:

- Status, the answered date, and the answer with `**Answered by:** agent, unreviewed` and its sources.
- For `partial`, `needs-data`, `needs-person` and `no-change`, append a dated note inside the question (`<date> answer run:`) instead of rewriting what is there.
- Recount the header tallies from the file (`question-queue.py status <repo>`); never carry a count forward.

Then the domain record, when the answer changes it: the rule's **Why**, a correction, or confidence raised per `AGENTS.md` (Confidence Levels) with the cited source. Add a change-log row: `<date> | Answer run (no code catch-up): <what changed, one line> | <Q-id>`.

For every `answered`, `moot` and `partial` verdict, whether or not a rule changed, update each domain record that names the question (grep the repo's `domains/` for its ID): its **Open questions:** header and any list of open questions in it. Mark the question answered, moot or partial, and lower the unresolved count for the first two.

For `needs-person`, regenerate `questions-for-people.md` in the repo's knowledge base from `question-queue.py list <repo> --outcome needs-person` plus this run's. Group by audience. One entry per question: its ID and title, the bounded options, and the one-line evidence. It is the list a person works through when they are back, so it holds only what is still open.

With `--dry-run`, print the checked verdicts and write nothing, then stop the broker. Snippets it saved are still written; name them in the report.

### 7. Record

After the edits, so the stored digest matches the new text:

```bash
question-queue.py record <repo> <Q-id> <outcome> --sources-tried code,history,tracker [--settled-by history]
```

`--sources-tried` lists only what was really tried: a source left for the queue isn't one.

<!-- fence: frozen -->
### 8. Close the run

In this order:

1. Log the run. It pauses all answer runs, and exits 1, when more than 30% of the verdicts were demoted:

   ```bash
   question-queue.py finish --verdicts <n> --demoted <n> --refusals <n> --broker on|off
   ```

2. With `--scorecard`, do **Scorecard**.
3. Record the quality scores of each repo the run touched: `knowledge.py quality --repo <repo> --record`.
4. Lint every file the run wrote or changed, the broker's snippets included: `phi-lint.py <file>…`. On any hit, don't commit the flagged files; leave them for a person and pause:

   ```bash
   question-queue.py pause all "phi-lint: <rule> in <path>"
   ```

5. Commit (below).
6. Alert for every critical defect this run noted. `question-queue.py defects --since <run date> --min critical` lists them; for each, send one notification, with no PHI in it:

   ```bash
   bb push-notifications send --title "Critical defect: <repo> <Q-id>" --body "<the defect in one line>" --thread "$BB_THREAD_ID"
   ```

   This goes to the person's own devices, not a tracker or chat.
7. `broker.sh stop <broker>`.
<!-- /fence -->

### 9. Commit

Only the files this run edited, by path, one commit per repo per run:

```bash
bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "knowledge-extraction: answer run <repo> (<n> answered, <n> parked)" <paths>
```

Name both the old and the new path of a moved request. The run-wide files go with the last repo's commit: `answer-runs.json`, `quality.jsonl`, `scorecard.md` and `.answer-paused`, whichever changed, all in `output/knowledge-extraction/`.

`git -C "$GREYBEARD_DATA" revert <sha>` undoes a run. Relay the script's last line when it says it skipped or the push failed.

<!-- fence: frozen -->
## Kill switch

While `output/knowledge-extraction/.answer-paused` exists, every answer run stops at step 0. `question-queue.py` writes it, after too many demotions (`finish`) or a lint hit (`pause`). A person deletes it once the cause is fixed.

## Scorecard

With `--scorecard` (every other Sunday's run), in this order:

1. Take the accuracy sample for each repo: `knowledge.py quality sample <repo> --n 20 --seed <date>`. A helper that wrote none of those rules re-reads each against `origin/main`, one repo at a time, and calls it holds, partly, wrong or gone. Record it: `knowledge.py quality verified <repo> --holds n --partly n --wrong n --gone n`.
2. After step 8.3, append both blocks to `output/knowledge-extraction/scorecard.md`:

   ```bash
   { question-queue.py status --scorecard; knowledge.py quality; } >> "$GREYBEARD_DATA/output/knowledge-extraction/scorecard.md"
   ```
<!-- /fence -->

## State

`question-attempts.json`, beside `open-questions.md`, written only by `question-queue.py record`:

```json
"Q-BILL-011": { "attempted_at": "2026-12-02", "outcome": "answered", "settled_by": "history",
                "sources_tried": ["code", "history"], "digest": "3f2a9c1b7e04" }
```

The digest is of the question's text when it was recorded. A catch-up or harvest that adds to the question changes the digest, which puts it back in the queue with the new evidence. `sources_tried` adds up across attempts. Answer never touches `.extraction-state.json`.

`answer-runs.json`, one level up, is written only by `question-queue.py finish`.

## Report

```
Answer run: <repo> · <n> tried · <n> answered · <n> moot · <n> partial · <n> needs data · <n> needs a person · <n> no change · commit <sha>
Broker: <signed in | signed out> · <n> drained · <n> still queued · <n> refused
Critical defects: <repo> Q-… <one line each, or "None">
Backlog: <question-queue.py status output>
Answered: Q-… <one line each, with the source>
Likely defects: Q-… <severity> · <one line each, most severe first, or "None">
Demoted in check: Q-… <what the citation didn't support, or "None">
Paused: <reason, or "No">
```
