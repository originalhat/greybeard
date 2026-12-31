# Knowledge Extraction

Extracts business logic from code into living documentation. Not API docs: the decisions, constraints, and rules that explain *why* the code does what it does, with a confidence level on each and a list of what only a human can answer.

```
extract knowledge from <repo-name>
catch up knowledge for <repo-name>
harvest knowledge from <bb thread id>
harvest knowledge from ticket <key or URL>
answer questions for <repo-name>
```

## How it works

1. **Crawl** the repo into a structural map
2. **Extract** business rules
3. **Research** evidence for each rule (tests, commits, docs)
4. **Interrogate** the gaps
5. **Synthesize** the knowledge base, aligning terms across related repos at integration points

`catch up` re-runs only on what changed since the last extraction.

**Harvest** takes what a bb thread settled that the code can't show (answered open questions, the reasons behind rules, corrections, terms) into the records and commits it. [Tidy](../tidy/) runs it for every track. See [`HARVEST.md`](HARVEST.md). A closed on-call ticket and the changes it led to are harvested the same way, on the PHI-approved provider only: see [`TICKET-HARVEST.md`](TICKET-HARVEST.md).

**Answer** works down the open questions without waiting for a person. It tries a batch against code, history, sibling repos, tickets, docs and observability, closes only what it can cite (marked as an unreviewed agent answer), and parks the rest by who or what can settle them. See [`ANSWER.md`](ANSWER.md).

## Output

In `$GREYBEARD_DATA/output/knowledge-extraction/{repo}/`:

- `domains/`: one record per domain, the canonical reference for business rules
- `ubiquitous-language.md`: a glossary of domain terms, their relationships, and naming quirks
- `open-questions.md`: questions for a subject-matter expert where intent couldn't be determined

## Used by other workflows

`scripts/domain-context.py <repo> <files>` prints only the rules, open questions, and terms for a set of files, flags rules whose anchored code is gone, and counts commits since extraction. It feeds the review's `Domain Knowledge` lens, improve's slice scouting, implement's investigation, and validate's change map.

`scripts/domain-load.py <repo>` reports how much change each domain took per month: how many domains were active and how much new product code appeared (breadth), and how many authors worked in each domain and whether one effort or several did the work (crowding). With `--change <head>` it draws a saturation gauge for one pending change: the last 30 days as bars against limits a person pinned in `$GREYBEARD_DATA/overlays/saturation/<repo>.json`, with a second mark at the usual pace. The code review prints it at the top of its report.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
