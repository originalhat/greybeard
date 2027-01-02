# Knowledge Extraction Workflow

A multi-agent pipeline for extracting business logic from code into a living knowledge base. The goal is not API docs—it's surfacing the *decisions, constraints, and rules* that explain *why* the code does what it does.

## Directory Structure

```
knowledge-extraction/
├── AGENTS.md                  ← You are here
├── HARVEST.md                 ← Domain knowledge from bb threads (run by tidy)
├── TICKET-HARVEST.md          ← Domain knowledge from a closed on-call ticket and its related changes
├── runs/                      ← The prompt each scheduled run follows (nightly answer run, which then starts the knowledge retro; weekly catch-up)
├── ANSWER.md                  ← Work down the open questions from code, history, tickets, production and observability
├── BROKER.md                  ← The Bedrock child that does the lookups that may hold PHI
├── scripts/broker.sh          ← Start, ask and stop the broker; a reply is printed only after phi-lint (tests in scripts/test/)
├── scripts/question-queue.py  ← The open questions to try next, which were tried, the broker queue, likely defects by severity, the kill switch and scorecard (tests in scripts/test/)
├── scripts/knowledge.py       ← Search all of it through a generated index: search, get, file, term, questions; quality scores (tests in scripts/test/)
├── scripts/ticket-harvest.py  ← The ticket harvest's provider gate and state (tests in scripts/test/)
├── scripts/domain-context.py  ← The rules, open questions and terms for a set of files (tests in scripts/test/)
├── scripts/domain-load.py     ← How much change each domain took per month: breadth and crowding (tests in scripts/test/)
├── pipeline/
│   ├── 01-crawler.md          ← Phase 1: Structural mapping
│   ├── 02-extractor.md        ← Phase 2: Business logic extraction
│   ├── 03-researcher.md       ← Phase 3: Evidence gathering
│   ├── 04-interrogator.md     ← Phase 4: Gap analysis & SME questions
│   └── 05-synthesizer.md      ← Phase 5: Final knowledge base assembly
└── templates/
    ├── domain-record.md       ← Template for a documented domain
    ├── open-question.md       ← Template for an unresolved SME question
    └── ubiquitous-language.md ← Template for domain vocabulary
```

Output lives at `$GREYBEARD_DATA/output/knowledge-extraction/{repo}/` (beside the repos, `ticket-harvests.json` lists every ticket harvested):
```
{repo}/
├── .extraction-state.json  ← Last extracted SHA for incremental updates, and harvested threads and tickets
├── question-attempts.json  ← Which open questions an answer run tried, and how each ended
├── questions-for-people.md ← Open questions only a person can settle, by audience (written by answer runs)
├── broker-queue/           ← Broker requests waiting for a sign-in; sent ones in done/
├── data-checks/            ← The read-only production snippets the broker ran
├── domains/           ← One file per business domain
├── ubiquitous-language.md  ← Domain vocabulary for this repo
└── open-questions.md  ← Compiled SME questions
```

---

## How It Works

The pipeline runs in five sequential phases. Agents can run in parallel within a phase, but phases must complete before the next begins.

```
Phase 1: Crawl         →  Raw structural map of the codebase
Phase 2: Extract       →  Business rules identified within that structure
Phase 3: Research      →  External evidence gathered (git, tickets, tests, docs)
Phase 4: Interrogate   →  Gaps surfaced as SME questions
Phase 5: Synthesize    →  Everything merged into the final knowledge base
```

---

## Key Concepts

### Domain
A coherent area of business behavior—not necessarily a folder or module. Examples: "subscription billing," "user permissions," "order fulfillment." Domains are identified during extraction, not assumed upfront.

### Business Rule
A specific encoded decision: a threshold, a gate, a special case, a transformation. Each rule gets a confidence level and a source.

### Confidence Levels

| Level | Meaning |
|-------|---------|
| `HIGH` | Confirmed by explicit source (comment, ticket, PR, test name, or SME) |
| `MED` | Reasonably inferred from code structure and context |
| `LOW` | Speculative—agent could not determine intent |

`LOW` confidence items automatically become open questions for SME review.

### Ubiquitous Language
A glossary of domain-specific terms used in the codebase. Captures what terms mean in this context, how they differ from generic usage, and relationships between concepts. Essential for onboarding and preventing miscommunication.

---

## Outputs

### Domain Records (`$GREYBEARD_DATA/output/knowledge-extraction/{repo}/domains/`)
One markdown file per domain, following `templates/domain-record.md`. These are the canonical reference for business logic.

### Ubiquitous Language (`$GREYBEARD_DATA/output/knowledge-extraction/{repo}/ubiquitous-language.md`)
A glossary of domain terms extracted from the codebase. Includes:
- Term definitions as used in this codebase
- Relationships between terms
- Common confusions or naming quirks
- Cross-repo term alignment notes

### Open Questions (`$GREYBEARD_DATA/output/knowledge-extraction/{repo}/open-questions.md`)
Structured questions for SME review where agents couldn't determine intent.

---

## Cross-Repo Analysis

Repos often interact with each other. During extraction:

1. **Identify Integration Points**: Note where code calls or is called by other repos
2. **Compare Terminology**: Flag terms that differ across repos (same word, different meaning)
3. **Trace Data Flow**: Document how entities flow between repos
4. **Check sources/AGENTS.md**: Understand repo relationships before analyzing

Cross-repo insights should be noted in:
- Domain records under "Boundaries" section
- Ubiquitous language under "Cross-Repo Notes"

---

## Running the Pipeline

### Prerequisites
- Access to the target repo under `$GREYBEARD_DATA/sources/`
- Access to git history and commit messages
- Access to linked issue tracker (if available)
- One or more humans available for SME review in Phase 4

### Execution

1. **Phase 1**: Run one crawler agent per top-level domain/service
2. **Phase 2**: Run one extractor agent per crawler output file
3. **Phase 3**: Run one researcher agent per domain
4. **Phase 4**: One interrogator agent synthesizes all gaps into questions
5. **Phase 5**: One synthesizer agent produces the final output + ubiquitous language

### Keeping It Current

- On significant PRs, re-run Phase 2 on changed files only
- On major refactors, re-run the full pipeline for affected domains
- SME answers should be added directly to domain records
- Tag each domain record with the last date it was reviewed
- When a thread settles something the code can't show (an answer, the reason for a rule, a correction, a term), harvest it: `harvest knowledge from <thread id>…`, run by `tidy` for every track it cleans up. See `HARVEST.md`
- When an on-call ticket closes, harvest what it and its changes settled: `harvest knowledge from ticket <key or URL> [--unattended]`, on the PHI-approved provider only. See `TICKET-HARVEST.md`
- Work down the open questions without waiting for a person: `answer questions for <repo>`, built to run on a schedule. It works a few questions in series, sends lookups that may hold PHI through the broker (queueing them while Bedrock is signed out), closes only what it can cite, marks its answers `answered (agent, unreviewed)`, parks the rest by who or what can settle them, and pauses itself when its checks fail. See `ANSWER.md`

### Using the knowledge: `domain-context.py`

Workflows don't load whole records. They ask for the files they touch:

```bash
python3 ${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/domain-context.py <repo> [--sources <checkout>] [--ref origin/main] <file>...
```

It prints the rules whose `Location` names those files (without their evidence), the open questions whose code location names them, the glossary terms used in them, how many commits touched each file since extraction, and, for each rule with a symbol anchor, where that symbol is now or `Stale?` when it's gone. Paths match exactly, by trailing part (`stedi_plan_file_generator.rb`), by directory (`domains/claims/`), or by glob. `--sources` defaults to `$GREYBEARD_DATA/sources/<repo>`; pass the worktree when working in one. It doesn't fetch.

Used by: the code-review `DOMAIN-KNOWLEDGE` lens, `improve` slice scouting, `implement` step 2, and `validate`'s change map.

### How much change a domain is taking: `domain-load.py`

A product area can only take so much change in a period before the result gets fragmented or inconsistent. This script reports the load, month by month, from the domain records and the history of a branch:

```bash
python3 ${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/scripts/domain-load.py <repo> [--sources <checkout>] [--ref origin/main] [--since <date>]
```

It prints two measures:

- **Breadth by month**: changes, authors, active domains (3 or more changes), new directories of product code, files added, and the share of changes that touch a file a different author changed in the 14 days before. Many domains active at once with a jump in new directories means a lot of new product surface is landing together.
- **Crowding by domain**: for each active domain, its changes, its authors, and the share of the work the top two authors did. `crowded` is 4 or more authors with the top two at half or less: several unrelated efforts in one area. `concentrated` is 10 or more changes with the top two at 80% or more: one effort, such as an epic, which is not a concern by itself.

A change is one first-parent commit on the ref, so a squash merge or a merge commit counts once. A file belongs to the domains whose records name it; a test counts toward the file it tests; a file no record names counts toward the domain that holds most of the recorded files in its directory. A record that mentions a broad directory doesn't claim it unless most recorded files inside are its own. The report says what share of files matched each way, so a thin domain map is visible in the output. Bot changes, lockfiles, schema dumps and vendored code are left out. `--since` defaults to about six months back. It prints counts only, never author names, and it doesn't fetch.

For one pending change, `--change <head>` prints a gauge instead of the monthly tables:

```bash
python3 ${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/scripts/domain-load.py <repo> [--sources <checkout>] [--ref origin/main] --change <head>
```

```
Saturation · app · 30 days to 2026-06-30, with this change
Each bar fills to its limit at │, pinned from 1.5x the median 30 days from 2026-01-01 to 2026-04-30 (4 windows). ┊ marks the usual 30 days over the 150 days before.

changes          ██████████████████┊█│████         48 / 40   usual 37    over, crossed by this change
active domains   ██████████████┊░░░░░│              6 / 8    usual 6
new directories  █████████┊░░░░░░░░░░│              2 / 4    usual 2     +1 from this change
billing          ████████████████████│████┊█████    9 / 6    usual 7.5   over · 4 authors, one new with this change, crowded

Over the limit: changes, billing.
Usual pace is past the pinned limit: billing.
```

The window is the 30 days up to the latest commit on the ref, and the change is the diff `<ref>...<head>` counted as one more change by the author of `<head>`. There is a row for the whole app's changes, active domains and new directories, and a row for each domain the change touches. `crossed by this change` means the measure was at or under its limit before this change. The code-review pipeline prints this gauge in every report (step 3b).

Each row has two marks:

- **The limit (`│`) is pinned.** A person sets it in `$GREYBEARD_DATA/overlays/saturation/<repo>.json` and it stays there until a person changes it. A limit that followed recent history would rise every time the team went over it, and a sustained overload would read as normal.
- **The usual pace (`┊`) rolls.** It is the median of the five 30-day windows before this one. When it sits past the limit, the closing line `Usual pace is past the pinned limit: …` says the pace the limit was set against is no longer the pace the team works at. That is the moment to decide on purpose: slow down, or raise the limit because the area has taken the change well.

A measure with no pinned limit uses 1.5 times the usual, never below 1 change, 1 active domain, 2 new directories, or 3 changes in a domain, and its row says `rolling limit`. A repo with less than 30 days of earlier history has no usual pace, and a row with no limit of either kind prints its count alone.

`--propose-limits <start>..<end>` prints the content for the limits file from a period you choose as calm: 1.5 times the median 30-day window in it, with the same floors, for the app and every recorded domain.

```bash
python3 ${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/scripts/domain-load.py <repo> --propose-limits 2026-01-01..2026-04-30 > "$GREYBEARD_DATA/overlays/saturation/<repo>.json"
```

```json
{
  "basis": "1.5x the median 30 days from 2026-01-01 to 2026-04-30 (4 windows)",
  "app": { "changes": 40, "active domains": 8, "new directories": 4 },
  "domains": { "billing": 6, "scheduling": 3 }
}
```

`basis` is free text the gauge prints, so say where a number came from when you edit one by hand. The 1.5 is a starting guess, not a measured capacity: change a limit when what happened after a busy month says it was wrong. Only a person edits this file; no workflow rewrites it.

The numbers say where to look, not what is wrong. When a month or a domain stands out, read the surfaces that landed in it side by side for the same job done two ways.

### Incremental Extraction (Catch-Up)

Each repo's output directory contains a `.extraction-state.json` file that tracks the last extracted commit:

```json
{
  "repo": "myapp",
  "last_extracted_sha": "8305c63c...",
  "last_extracted_at": "2026-04-01T10:45:00Z",
  "domains_updated": ["billing", "notifications"],
  "notes": "Brief summary of what was extracted"
}
```

**To catch up on a repo:**

```
catch up knowledge for <repo-name>
```

This will:
1. Read `.extraction-state.json` to find the last extracted SHA
2. Diff from that SHA to current `origin/main`
3. Analyze only the changed files
4. Update affected domain records. Write each rule's `Location` with its symbol anchor (`templates/domain-record.md`), and add anchors to the rules you touch that lack one
5. Update the state file with the new SHA. Keep `thread_harvests` and `ticket_harvests` as they are; harvest owns them
6. Commit and push the files this catch-up wrote, by path: `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "knowledge-extraction: catch up <repo> (<old sha>..<new sha>)" <paths>`. Other workflows may have uncommitted output there, so never `git add -A`

**Manual diff command:**
```bash
cd "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/<repo>" && git fetch origin
git log <last_sha>..origin/main --oneline --no-merges
git diff <last_sha>..origin/main --stat
```

---

## Related

- **sources/AGENTS.md**: Describes repo relationships and cross-repo considerations
- **${GREYBEARD_ROOT}/workflows/code-review/**: Uses extracted knowledge for contextual code review
