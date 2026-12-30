# Answer: work down the open questions

A catch-up raises questions faster than people answer them, and many don't need a person. The code changed since, a ticket states the intent, the other repo holds the other half, or a monitor shows whether the path runs. Answer takes a batch of open questions, tries each against the sources below, and writes back what it found. What still needs a person leaves sharper, with the evidence attached and sorted by who to ask.

`answer questions for <repo> [--limit N] [--dry-run]`. The limit defaults to 10. It is built to run unattended on a schedule: it never stops to ask, and it never posts to a tracker, chat or PR.

`answer questions for <repo> --data-checks` runs the production checks earlier runs parked (**Data checks** below).

## What counts as an answer

An answer cites something another person can open: a path and line at a named SHA on `origin/main`, a PR number, a ticket ID, a doc URL, or a monitor or metric query with the date it was read. A claim with no citation is not an answer.

Questions come in two kinds, and they are held to different standards:

- **Fact:** what the code does now, whether a path is still reachable, whether the other repo's change shipped, whether a job calls this. Sources settle these.
- **Intent:** whether a behavior is intended, what it should do, who decides. Code shows what happens, not what was meant. An intent question is answered only when a ticket, PR description, design doc or code comment states the intent in words. Reasoning from how the code behaves is evidence to attach, never the answer.

Three limits on what an agent may close:

- An agent's answer is written as `answered (agent, unreviewed)`, never as an SME answer. A person's review turns it into `answered`.
- A question rated `Critical`, or whose audience is legal, compliance, security or finance, is never closed by the agent, whatever it found. Attach the evidence and park it `needs-person`: accepting that risk is a person's call.
- A likely defect is not filed anywhere. Note it in the question (`**Likely defect (agent, <date>):** …`) and list it in the report.

## Sources, cheapest first

Stop at the first one that settles the question.

| # | Source | Good for | How |
|---|--------|----------|-----|
| 1 | Code at `origin/main` | Questions the code has since settled or removed | `git fetch origin` in `$GREYBEARD_DATA/sources/<repo>` (fetch only; never pull, reset, stash or clean), then read `git show origin/main:<path>` |
| 2 | History and PRs | Why a value is what it is, when a gate moved | `git log -S '<symbol>' origin/main`, then the PR's description and review threads |
| 3 | Sibling repos | The other half of an integration: did the client ship, what does the consumer read | The repos in `$GREYBEARD_DATA/overlays/repos.md`, at their `origin/main` |
| 4 | Tickets | Stated intent, acceptance criteria, recorded decisions | The trackers in `$GREYBEARD_DATA/overlays/trackers.md`: the ticket a PR names first, then a search |
| 5 | Team docs | Policy, process, vendor contracts | Whichever wiki or docs connector is connected. None connected: skip it and say so |
| 6 | Greybeard's other records | How a rule behaves in practice | The other repos' domain records and glossaries, on-call runbooks and audit logs, the review calibration ledger, all under `$GREYBEARD_DATA/output/` |
| 7 | Observability | Whether a path runs and how often, whether a monitor exists, error rates | The service named in `overlays/repos.md`. Aggregates only: counts, rates, monitor names. Never copy a log line |
| 8 | Production data | Flag states, whether a state ever occurs, how many records sit in it | Never from this run. Park it `needs-data` |

Sources 1 to 4 and 6 are always tried before a question is parked. Record what was searched and came back empty in the question's **Evidence gathered**, so the next attempt doesn't repeat it.

## Outcomes

| Outcome | When | What is written |
|---------|------|-----------------|
| `answered` | Citable evidence settles it, within the limits above | Status `answered (agent, unreviewed)`, the answer and its source, the domain record |
| `moot` | The code or feature the question was about is gone | Status `wont-answer (moot: <what removed it>)` |
| `partial` | Part of it is settled | Status `partially answered`, a dated note saying which part and what is left |
| `needs-data` | Only production data can settle it | A dated note, and a check in `data-checks/` |
| `needs-person` | An intent question with no stated intent, or one the limits reserve for a person | The question rewritten as bounded options with the evidence, and a line in `questions-for-people.md` |
| `no-change` | Nothing new was found | A dated line in **Evidence gathered** listing what was searched |

## PHI

Everything written lands in `$GREYBEARD_DATA`, which stays PHI-free. Follow **PHI first** in `HARVEST.md`: write the general fact, never a person, a record ID, or a production URL that names one. From observability and production, only counts, booleans, flag states and monitor names reach the records.

## Steps

### 1. Pick

```bash
python3 ${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/question-queue.py next <repo> --limit <N>
```

It lists open questions by priority, skipping those tried in the last 30 days and those parked, unless their text changed since. Nothing ready: report that and stop. Fetch `origin` in the repo and its siblings once, before the subagents start.

Group the picked questions the file says to answer together, or that share a code location. Each group is one unit of research.

### 2. Research

One mid-tier subagent per unit, all started together (`RUNTIME.md`, Subagents). Give it the question blocks as written, this file's **What counts as an answer**, **Sources** and **PHI** sections, the repo's `domains/` path, and the checkout paths. It never edits files, and returns one block per question and nothing else:

```
- id: Q-BILL-011
  kind: fact | intent
  outcome: answered | moot | partial | needs-data | needs-person | no-change
  says: <the answer, or what is settled and what is left, in plain sentences>
  sources: <path:line @ sha | PR #n | ticket id | doc URL | monitor or query, date read>, one per line
  searched: <sources tried that came back empty>
  record: <domain record file + rule the answer changes, and how; or "none">
  options: <for needs-person: the two or three bounded options, and who decides>
  check: <for needs-data: what to count or read, on which table or flag>
  defect: <one line, if the evidence shows a likely defect; else omit>
```

### 3. Check

The parent, not the subagent. Subagents report with the same confidence whether they are right or wrong, so every `answered`, `moot` and `partial` verdict is checked before it is written:

- Open each cited source yourself. If it doesn't say what the verdict says, demote the verdict to `partial` or `no-change`.
- An intent question answered from code behavior alone becomes `needs-person`, with the behavior kept as evidence.
- Apply the three limits in **What counts as an answer**.
- Check every block against **PHI**.

### 4. Apply

Edit each question in the file's existing format:

- Status, the answered date, and the answer with `**Answered by:** agent, unreviewed` and its sources.
- For `partial`, `needs-data`, `needs-person` and `no-change`, append a dated note inside the question (`<date> answer run:`) instead of rewriting what is there.
- Recount the header tallies from the file (`question-queue.py status <repo>`); never carry a count forward.

Then the domain record, when the answer changes it: the rule's **Why**, a correction, or confidence raised per `AGENTS.md` (Confidence Levels) with the cited source. Add a change-log row: `<date> | Answer run (no code catch-up): <what changed, one line> | <Q-id>`.

With `--dry-run`, print the checked verdicts and write nothing.

### 5. Park

- **`needs-person`:** regenerate `questions-for-people.md` in the repo's knowledge base from `question-queue.py list <repo> --outcome needs-person` plus this run's. Group by audience. One entry per question: its ID and title, the bounded options, and the one-line evidence. It is the list a person works through when they are back, so it holds only what is still open.
- **`needs-data`:** append the check to `data-checks/<date>.rb` in the repo's knowledge base, one labelled section per question, following the snippet rules in `$GREYBEARD_DATA/overlays/consoles.md`: read-only, counts, booleans and flag states only, scoped to what the question names, every table and column checked against `origin/main`, and `ruby -c` clean. This run never connects to production.

### 6. Record

After the edits, so the stored digest matches the new text:

```bash
python3 ${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/question-queue.py record <repo> <Q-id> <outcome>
```

### 7. Commit

Only the files this run edited, by path, one commit per repo per run:

```bash
bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "knowledge-extraction: answer run <repo> (<n> answered, <n> parked)" <paths>
```

`git -C "$GREYBEARD_DATA" revert <sha>` undoes a run. Relay the script's last line when it says it skipped or the push failed.

## Data checks

`--data-checks` runs the pending files in `data-checks/` and writes the results back. It runs only where `$GREYBEARD_DATA/overlays/consoles.md` names a read-only runner for the repo and this thread meets that runner's conditions. Otherwise it changes nothing and lists the pending files for a person to run.

- Re-check each file against `origin/main` before running it; the schema may have moved since it was written.
- One run per file. If the runner refuses a snippet, rewrite the snippet; never work around the runner.
- Each result goes through steps 3 to 7 like any other verdict, with the source `production read, <date>`. The limits on what an agent may close still hold.
- Move a file that ran to `data-checks/done/`.

## State

`question-attempts.json`, beside `open-questions.md`, written only by `question-queue.py record`:

```json
"Q-BILL-011": { "attempted_at": "2026-12-02", "outcome": "needs-person", "digest": "3f2a9c1b7e04" }
```

The digest is of the question's text when it was recorded. A catch-up or harvest that adds to the question changes the digest, which puts it back in the queue with the new evidence. Answer never touches `.extraction-state.json`.

## Report

```
Answer run: <repo> · <n> tried · <n> answered · <n> moot · <n> partial · <n> needs data · <n> needs a person · <n> no change · commit <sha>
Backlog: <question-queue.py status output>
Answered: Q-… <one line each, with the source>
Likely defects: Q-… <one line each, or "None">
Demoted in check: Q-… <what the citation didn't support, or "None">
```
