# On-Call

Triages engineering on-call (ER) tickets and turns every resolution into durable knowledge: a hierarchy of short, self-contained runbooks plus a PHI-free audit trail. Each ticket either matches an existing runbook or produces a new one, so the corpus improves itself. Spans `origami_claims`, `care_platform`, and `sana_mobile`.

```
triage <Jira ticket URL>
triage ER-1477
```

## How it works

1. **Triage.** Gather the ticket, classify it (ops change, investigation, or bug), match a runbook, and investigate the code.
2. **Confirm** the root-cause hypothesis with read-only snippets before proposing any data change. You run them and report back.
3. **Propose a fix**: a self-service redirect where possible, otherwise a specific, confirmed change.
4. **`on-call publish`** posts the reviewed analysis back to the ticket, after you confirm.
5. **`on-call capture`** writes a PHI-free audit entry, creates or updates runbooks, and logs any code bugs to the On-call bugs Linear project.
6. **`on-call curate`** keeps the corpus organized, deduplicated, and re-verified against current code.
7. **`on-call sync`** publishes the runbooks into the app repo at the end of a shift via a branch and PR.

## Output

Runbooks and audit logs live in `$GREYBEARD_DATA/output/on-call/` and are the source of truth. They are PHI/PII-free; the Jira ticket ID is the pointer to real identifiers.

Needs the `atlassian` (Jira) MCP, declared in the plugin's `.mcp.json`. The `/oncall` slash commands inside `origami_claims` are separate and left as-is.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
