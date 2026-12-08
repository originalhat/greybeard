# Improve

Small, continuous improvements to a codebase you already have. A run is a number of rounds on one branch. Each round looks closely at 2-3 related files, writes down what it learned, and builds the best thing in the backlog as its own reviewed commits.

Over time the notes add up. Runs don't re-read the whole repo; they grow a per-repo knowledge base of conventions, recurring patterns, and evidence-backed candidates. A problem seen in three places becomes a candidate of its own, or a ticket when it's too big for a round, so the view widens while the cost per round stays flat.

```
improve --rounds 10 --pr
improve --focus perf --rounds 3
improve --loc 1000 --pr
improve discover --slices 3
improve I-12 I-15
improve status
improve reject I-7 "we keep these separate on purpose"
```

## How it works

1. **Preflight.** Pull production hotspots from Datadog APM and map the slowest endpoints and jobs to their files. Make one `improve/<date>-batch` branch.
2. **Each round**, in its own subagent:
   - Pick a slice: the most-changed, most review-flagged, or slowest-in-production file not yet visited, plus the files that change with it
   - Scout it with the [code-review](../code-review/) lenses applied to existing code
   - Record conventions, patterns, and candidates in the knowledge base
   - Build the best backlog candidate through [implement](../implement/), reviewed on its own and checked against a scope gate (8 files, 250 lines, no migrations, dependencies, CI, routes, or auth)
3. **Between rounds** the parent checks the commits, keeps the branch mergeable with main, and steers the next round through a shared brief.
4. **Finish.** One [validate](../validate/) of the combined behavior changes, fixes for anything the branch broke, defects found along the way filed in Linear, and with `--pr` one draft PR.

## Commands and options

| Command | Effect |
|---------|--------|
| `--rounds N` | Number of rounds (default 1) |
| `--loc N` | Keep going until the branch reaches N changed lines (20-round cap) |
| `--focus <path>` / `--focus perf` | Limit slices to a path, or to production hotspots only |
| `--worktree` | Run in a sibling worktree |
| `--pr` | Open one draft PR at the end |
| `--no-validate`, `--no-file` | Skip the final validate, or skip filing defects |
| `improve discover` | Scout and record without building |
| `improve I-<n> …` | Build specific backlog candidates |
| `improve status` | Show the backlog, and compare production p95 for merged performance work |
| `improve reject I-<n> "<why>"` | Drop a candidate and remember why |

Behavior-preserving changes are the default. A small behavior change with a big structural payoff is built but flagged, with before and after screenshots. Performance changes ship with a test that counts the work (queries, requests, renders) before and after.

Work too big for a round becomes a proposed tech-debt ticket, filed only when you approve it, recommending one PR or, past a high bar, a [campaign](../campaign/). Improve never starts either itself, never stacks PRs, and never merges.

The knowledge base lives in `$GREYBEARD_DATA/output/improve/{repo}/`.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
