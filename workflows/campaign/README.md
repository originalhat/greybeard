# Campaign

Large-scale, systematic refactoring across many files and many sessions: migrations, architectural transitions, coverage sweeps. Unlike the workflows that surface problems you don't know about, a campaign executes a goal you already have. You say what "done" looks like in plain English; the pipeline writes the recipe, tracks progress, and makes the changes in reviewable batches.

```
campaign plan <goal> in <repo-name>
campaign continue <campaign-name> in <repo-name>
campaign status <campaign-name> in <repo-name>
```

## How it works

1. **Plan.** Interpret the goal and write a recipe with done criteria (Planner, top tier)
2. **Inventory.** Find every in-scope item and assess its current status in parallel (Inventorier, mid tier)
3. **Batch.** Group items into prioritized batches (Coordinator, top tier)
4. **Execute.** One commit per item (Executor, mid tier, parallel)
5. **Verify.** Check each item against the done criteria (Verifier, mid tier, parallel)
6. **Review.** First-pass code review, auto-fix, and a summary for you (Reviewer, top tier)
7. You review and merge the batch branch, then `campaign continue`

Campaigns run autonomously or guided, and domain-driven campaigns can use [knowledge-extraction](../knowledge-extraction/) output to plan. [`context/`](context/) holds archetype-specific gotchas (domain refactors, JS to TypeScript, and so on).

## Output

Per campaign, in `$GREYBEARD_DATA/output/campaigns/{repo}/{campaign}/`:

- `campaign-strategy.md`: the recipe, done criteria, edge cases, and execution mode
- `campaign-inventory.md`: every item with its DONE / TODO / BLOCKED / IN-PROGRESS status
- `campaign-plan.md`: batches, priorities, and a progress dashboard
- `batch-{N}-review.md`: the first-pass review of each batch

Full agent instructions: [`AGENTS.md`](AGENTS.md).
