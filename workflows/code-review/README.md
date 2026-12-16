# Code Review

Reviews a PR or branch the way a careful senior engineer would: against general technical lenses, your team's hard-won context, and the target repo's own docs. Every finding is fact-checked against the code before it reaches you, and the report leads with impact.

```
review <github PR URL>
review <branch-name> in <repo-name>
```

## How it works

1. Resolve the PR to a repo and branch (or take the branch given) and diff against `origin/main`
2. Read the target repo's own `CLAUDE.md` / `AGENTS.md` and any docs on the path to a touched file
3. Evaluate the diff against each applicable lens in parallel, plus team context
4. Fact-check every finding, and the PR description's premises, against the actual codebase
5. Check integration points in related repos for breaking changes
6. Report: a saturation gauge (how much change the product area took in the last 30 days, as bars against a limit, and whether this change crosses one), then a pass/fail/nit tally, numbered failures each with a one-sentence fix, nits as one line each, and pre-existing issues set apart

Each review writes a run record to `$GREYBEARD_DATA/output/code-review/{repo}/runs/`.

## Modes

| Mode | What it does |
|------|--------------|
| `review --fix` | Classifies findings, auto-applies the safe ones as separate commits, and re-reviews until clean (3-round cap). A branch already reviewed gets a review of only the new commits. Never pushes. See [review-fix](../review-fix/). |
| `review --interactive` | Prints the report, then walks the failures one at a time, drafting a PR comment in your voice and posting inline to GitHub only after you approve it |
| `review --calibrate <PR URL>` | After a human-reviewed PR merges, compares each human review thread with the run records: caught, found late, misjudged, never raised, or not a miss. Proposes a lens rule when the same gap shows up on two or more PRs |
| `review --backtest` | An offline eval: replays the review on a golden set of past PRs with known bugs and scores catches against the accepted baseline. Run it before changing a lens, context file, pipeline step, or model tier |

## Lenses

| Category | Lenses |
|----------|--------|
| Security and privacy | Auth, PHI/PII/HIPAA, Embedded Integration Security, Cross-Origin Requests |
| Data | N+1 Queries, Query Efficiency, Data Migrations, Idempotency, Bulk Write Safety, Concurrency and Locking, Invariants, Trigger Coverage |
| Architecture and design | Separation of Concerns, Extensibility, Clarity and Simplicity, Object Design, Behavioral Parity, Domain Knowledge, Opportunistic Refactor, Diff Trim |
| Infrastructure | Cron, Job Configuration, WebSocket Broadcasts, External Integration Resilience |
| Compatibility and contracts | API Breaking Changes, Browser Compatibility, Client-Server Data Contracts, Route and URL Helper Context |
| React and TypeScript | Hooks, Performance, State, Type Safety, Defensive Code |
| Quality and risk | Testing Coverage, Test Audit, Accessibility, Design Consistency, PR Risk |

`Domain Knowledge` reads [knowledge-extraction](../knowledge-extraction/) output, and `Design Consistency` reads the [design-audit](../design-audit/) spec.

## Make it yours

- [`context/`](context/) holds team-specific criteria: `GOTCHYAS.md` (known pitfalls), `NITS.md` (style preferences), `REVIEWER-PRIORS.md` (what your human reviewers tend to flag).
- Private lenses and context that can't live in a public repo go in `$GREYBEARD_DATA/overlays/code-review/lenses/` and `context/`. The review picks them up automatically, as does every workflow built on it.
- Add a lens by dropping a file into [`lenses/`](lenses/) following [`lenses/AGENTS.md`](lenses/AGENTS.md).

## Scripts

| Script | Answers |
|--------|---------|
| `scripts/last-reviewed-sha.sh` | Has HEAD been reviewed? (used by the pre-push warning hook) |
| `scripts/review-scope.sh` | Full review, review of only the new commits, or none? |
| `scripts/open-findings.py` | Which findings and nits on this branch did nobody fix or decide? |
| `scripts/review-precision.py` | Per lens, how often were kept findings acted on? |
| `scripts/golden.py` | The backtest's cases, worktrees, and scores |

Full agent instructions: [`AGENTS.md`](AGENTS.md).
