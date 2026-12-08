# Review-Fix

The `--fix` mode of [code review](../code-review/). Where `review` stops at a report, `review --fix` fixes what is safe to fix, commits it, and reviews again, so you only see the findings that need a human.

```
review --fix
review --fix <branch-name> in <repo-name>
review --fix --full
```

## How it works

1. **Scope.** A branch reviewed before gets a review of only the commits since (2-round cap), unless they are a large share of the branch or touch migrations or config. `--full` forces a full review.
2. **Triage.** Classify each finding by remedy: safe to auto-fix, or needs you.
3. **Fix.** Apply the safe ones and commit them separately from the author's commits, one commit per round.
4. **Gate.** Re-review with a fresh pass. Loop until nothing auto-fixable remains or the 3-round cap hits.

You get the usual report covering what is still open, with a short "Auto-fixed" table on top.

## Guarantees

- Never pushes. The branch stays local until you push it.
- Only runs on a branch you can write to, never on someone else's PR.
- Writes an audit record to `$GREYBEARD_DATA/output/code-review/{repo}/fix-runs/`, plus a normal review run record for every round.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
