# Knowledge retro report

Written to `$RETRO_HOME/knowledge/reports/YYYY-MM-DD.md`. A second run the same day appends `## Run 2`.

```markdown
# Knowledge retro · {YYYY-MM-DD}{ · report only}

Window: {start} → {end} ({timezone})
Runs read: {N} ({n} answer, {n} catch-up, {n} other) · {n} Bedrock threads skipped
Result: {changed: N | no easy wins | skipped: why}
Index hit@3: {hits}/{total} · kill switch: {clear | paused: why} · broker queue: {n, oldest date}

## Changes judged tonight
| id | self | metric | before → after | verdict | action |
|----|------|--------|----------------|---------|--------|

## Changes
### {id} · {problem in plain English}{ · self}
Evidence: {two or more runs, one line each}
Change: {files, and what differs}
Fence: {allowed | refused: reason}
Metric: {metric to judge in 7 days}
{Commit and rollback, or "not applied: why"}

## Not yet easy wins
- {pattern}: {why: one run only | no metric | fix unclear}

## Lenses
{one line per lens: what it found, or "none"}

## For Devin
- {what, why it is outside the fence or needs a decision}

## Missing inputs
- {input that didn't exist or couldn't be read} | none
```
