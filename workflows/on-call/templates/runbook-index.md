# On-Call Runbooks — {repo}

Router for on-call runbooks in `{repo}`. Each scenario is one self-contained file under a domain folder. The `triage` phase reads this file first to find a match before diving into code. Keep the symptom keywords good — they're how a novel ticket finds its runbook.

## Domain mapping

Domain folders loosely mirror the knowledge-extraction domains, but on-call tickets don't always map cleanly onto code-domain boundaries, so each scenario lives in its **closest operational home**. This table is the source of truth for where things go — check it before creating a new folder.

| Folder | Covers (operationally) | Nearest code domain(s) |
|--------|------------------------|------------------------|
| `{domain}/` | {what kinds of tickets land here} | {knowledge-extraction domain(s)} |
| `shared/` _(cross-repo dir)_ | Scenarios spanning multiple repos | — |

Seed the folder list from `$GREYBEARD_DATA/overlays/on-call/RUNBOOKS.md` when it exists, otherwise from the repo's knowledge-extraction domains.

## Scenarios

Grouped by domain folder. One row per scenario file.

### {domain}
| Scenario | Symptom keywords | File | Last verified | Tickets |
|----------|------------------|------|---------------|---------|
| {title} | {keyword, keyword} | `{domain}/{file}.md` | {date} | {TICKET-ID} |
