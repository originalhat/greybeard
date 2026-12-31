# Harvest: domain knowledge from a thread

A code catch-up reads what the code does. It can't read why. The why is often said out loud in a thread: a human answers an open question, explains a rule, corrects a record, or uses a term the glossary doesn't have. Harvest takes those from one or more bb threads and writes them into the domain records before the thread is forgotten.

`tidy` runs it for the track it is tidying. It also runs on its own: `harvest knowledge from <thread id>…` (or `--self` for this thread), optionally `--dry-run`.

A closed on-call ticket is harvested by `harvest knowledge from ticket <key or URL>`, which follows `TICKET-HARVEST.md`.

## PHI first

Everything harvested lands in `$GREYBEARD_DATA`, which stays PHI-free, and the threads richest in domain knowledge are often the Bedrock ones started for PHI work. So before any fact is taken, strip it to the rule and drop the case it came from. A candidate never carries:

- a member's or patient's name, date of birth, address, phone, or email
- member, subscriber, claim, or other production record IDs, or a vendor's patient ID
- a production URL that names a record
- a diagnosis, medication, amount, or date tied to one person

Write the general fact: "a member whose coverage ends mid-month keeps access until month end", not who it happened to. Staff roles and ticket IDs are fine. When a fact only makes sense with the identifier in it, drop it.

## What it takes, and what it leaves

Take only what the code can't show:

| Kind | Example | Goes to |
|---|---|---|
| **Answered question** | the human settles `Q-BILL-011` | `open-questions.md`: status `answered`, the answer, the source |
| **Reason for a rule** | "we hold ID cards until 1/1 because the carrier file only flips then" | the rule's **Why:** in the domain record, confidence raised to `HIGH` (SME) |
| **Correction** | the thread showed a recorded rule is wrong or gone | the rule, rewritten, with what showed it |
| **Term** | a word the team uses that the glossary lacks or defines differently | `ubiquitous-language.md` |
| **New question** | a gap the thread raised and didn't settle | `open-questions.md`, next free ID in that domain's prefix |

Leave out:
- Rules the diff itself encodes. `catch up knowledge for <repo>` reads those from the code and cites them properly.
- The agent's own claims, unless a human confirmed them, or they correct a record and the thread checked them in code at `origin/main`. A catch-up only re-reads changed files, so a record that's wrong about unchanged code stays wrong until something like this fixes it.
- Anything about how the work was done: tooling, review findings, test setup, steers about style.
- Threads already harvested, unless they have log events after their `harvested_at` (see State).
- From on-call threads, the incident itself: who or what was affected, counts, dates, record IDs, the investigation, console snippets and the fix. Those go through `on-call capture` into runbooks. The business rules a triage settled or relied on, and the reasons behind them, are taken like any other thread's.

## Steps

### 1. Pick the threads

- Given ids, or `--self`: those threads.
- From `tidy`: the threads in `bb thread list --json` and `bb thread list --archived --json` whose `environmentPath` is the track's worktree or whose `environmentBranchName` is its branch, plus the current thread when tidy was run with no target.
- Split off Bedrock threads (`providerId` is `acp-claude-bedrock`), even when named: they hold PHI, so only a model on Bedrock reads them (**Bedrock threads** below). Take only their ids from the list, never their titles or logs.
- Skip the harvest's own Bedrock children (title starts `harvest:`).
- Skip any thread already in State with no newer events (`bb thread log <id> --format json --all`, last `createdAt` ≤ `harvested_at`).

**Cheap filter.** Read the human's messages only (`bb thread log <id> --format minimal --all`, user turns). If none carry domain content (they only start the work, approve, or steer the code), record the thread as harvested with nothing taken and stop there for it. Most threads end here.

### Bedrock threads

When this thread is itself on Bedrock (its own `providerId` in `bb thread list --json`), read them like any other thread.

Otherwise hand them to one child thread on Bedrock, so their logs never reach this thread. Write the prompt to `$TMPDIR/harvest-bedrock-prompt.md`:

```
Run greybeard's knowledge harvest in Bedrock mode on threads <id>, <id>…
Greybeard root: <GREYBEARD_ROOT>. Follow <GREYBEARD_ROOT>/workflows/knowledge-extraction/HARVEST.md: PHI first, the State skip and cheap filter in step 1, and step 2.
Repo knowledge base: <path>. Track notes: <claude_notes/ and agent-summary.md paths, if any>.
```

```sh
bb thread spawn --project "$BB_PROJECT_ID" --parent-self --environment "$BB_ENVIRONMENT_ID" \
  --provider acp-claude-bedrock --model sonnet \
  --title "harvest: Bedrock threads" --prompt-file "$TMPDIR/harvest-bedrock-prompt.md" --json
```

Start it before reading the other threads, then `bb thread wait <id> --timeout 1h` and take its candidates from `bb thread output <id>`. Its candidates go through step 3 with the rest. If it can't start (no `bb`, no Bedrock provider) or fails, skip the Bedrock threads and say how many.

**In the child (Bedrock mode).** Read each thread as step 2 does, then go through every candidate against **PHI first** once more before answering: reword it to the general rule or drop it. Write nothing and commit nothing. The final answer goes back to a thread that isn't on Bedrock, so it holds the candidate list, the ids of threads with nothing domain-level, and nothing else: no quotes from the logs, no thread titles, no counts of members or records.

### 2. Read each remaining thread

One mid-tier subagent per thread, all started together in the foreground (RUNTIME.md, Subagents). Give it: the thread id, the repo, this file's **PHI first** section, **What it takes** table and **Leave out** list, the paths to that repo's `domains/`, `open-questions.md` and `ubiquitous-language.md`, and the track's `agent-summary.md` and `claude_notes/` if they exist (they record the human's steers and answers in one place). It reads `bb thread log <id> --format minimal --all`, and returns a list of candidates and nothing else, each as:

```
- kind: answered | why | correction | term | question
  repo: <repo the fact is about; may differ from the track's>
  target: <domain record file + rule name | Q-id | term>
  says: <the general fact, in one or two plain sentences, with nothing PHI first rules out>
  source: thread <id> msg <seq> (<human | verified in code at path:line>)
```

It never edits files.

### 3. Check each candidate

The parent, not the subagent:
- Open the target. Drop the candidate if the record already says it. If the record says something different, it's a **correction**; say what changed.
- No knowledge base for the repo (`$GREYBEARD_DATA/output/knowledge-extraction/<repo>/` missing): drop it and say so.
- No domain record fits: don't create one. List it as **unplaced** in the report.
- **PHI.** Check every candidate against **PHI first**, including those from the Bedrock child. Reword or drop.

### 4. Apply

- Write each candidate where the table says, in the record's existing format. A new rule's `Location` carries its symbol anchor (`templates/domain-record.md`). Source line: `SME: <role or name> in thread <id> (<date>)` for something a human said, `thread <id> (<date>), verified at <path:line>` otherwise.
- Raised confidence and answered questions follow `AGENTS.md` (Confidence Levels; "SME answers should be added directly to domain records").
- Add a row to each touched domain record's change log: `<date> | Thread harvest (no code catch-up): <what changed, one line> | thread <id>`.
- With `--dry-run`, print the candidates and write nothing.

### 5. Commit

`$GREYBEARD_DATA` is the private data repo (root `CLAUDE.md`, "Public and private"). Commit only the files this harvest edited, by path, so another workflow's uncommitted output stays out of it, and push:

```bash
bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "knowledge-extraction: harvest <repo> from thread <id>[, <id>…]" <paths>
```

One commit per harvest, so `git -C "$GREYBEARD_DATA" revert <sha>` undoes it. Relay the script's last line when it says it skipped or the push failed.

## State

Each harvested thread goes into the repo's `.extraction-state.json`, including threads that yielded nothing. Harvest never moves `last_extracted_sha`; it isn't a code extraction.

```json
"thread_harvests": {
  "thr_abc123": { "harvested_at": "2026-12-02T18:00:00Z", "taken": 3 }
}
```

A thread that touched two repos is recorded in both. The state change goes in the harvest's own commit, so it can't hold that commit's SHA; find it with `git -C "$GREYBEARD_DATA" log --grep <thread id>`.

## Report

```
Knowledge harvest: <n> threads read (<n> on Bedrock) · <n> skipped (nothing domain-level)
<repo>: <n> answered (Q-…) · <n> reasons · <n> corrections · <n> terms · <n> new questions · commit <sha>
Unplaced: <fact>: <why no record fits> (one line each, or "None")
```
