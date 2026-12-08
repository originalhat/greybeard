# Knowledge Extraction

Extracts business logic from code into living documentation. Not API docs: the decisions, constraints, and rules that explain *why* the code does what it does, with a confidence level on each and a list of what only a human can answer.

```
extract knowledge from <repo-name>
catch up knowledge for <repo-name>
harvest knowledge from <bb thread id>
```

## How it works

1. **Crawl** the repo into a structural map
2. **Extract** business rules
3. **Research** evidence for each rule (tests, commits, docs)
4. **Interrogate** the gaps
5. **Synthesize** the knowledge base, aligning terms across related repos at integration points

`catch up` re-runs only on what changed since the last extraction.

**Harvest** takes what a bb thread settled that the code can't show (answered open questions, the reasons behind rules, corrections, terms) into the records and commits it. [Tidy](../tidy/) runs it for every track. See [`HARVEST.md`](HARVEST.md).

## Output

In `$GREYBEARD_DATA/output/knowledge-extraction/{repo}/`:

- `domains/`: one record per domain, the canonical reference for business rules
- `ubiquitous-language.md`: a glossary of domain terms, their relationships, and naming quirks
- `open-questions.md`: questions for a subject-matter expert where intent couldn't be determined

## Used by other workflows

`scripts/domain-context.py <repo> <files>` prints only the rules, open questions, and terms for a set of files, flags rules whose anchored code is gone, and counts commits since extraction. It feeds the review's `Domain Knowledge` lens, improve's slice scouting, implement's investigation, and validate's change map.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
