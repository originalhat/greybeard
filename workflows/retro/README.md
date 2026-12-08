# Retro

A retrospective on how the agent has been working. It reads recent bb threads, measures where you had to correct, steer, retry, or wait, and proposes the most deterministic fix for each recurring pattern. It is the feedback loop for every other workflow in this repo.

```
retro
retro --days 7
retro --report-only
retro walkthrough
retro apply S-…
retro reject S-… "<why>"
retro rollback S-…
retro status
```

## How it works

1. **Gather** the threads since the last run (or the window you give)
2. **Summarize** each thread against the [lenses](lenses/): corrections, steers, tool failures, waiting, scope drift, unverified claims, and more
3. **Synthesize** recurring patterns, each with a quantified cost (count, minutes lost) and a proposed fix at the most deterministic rung available: config and tooling first, then structure, skill mechanics, memory, and prose rules last
4. **Report** every suggestion with its before and after impact, placed on a value by confidence 2x2
5. **Apply.** High-confidence fixes that are local and reversible are applied during the run and reported with a rollback. The rest are walked one at a time for your approval.

## Output

State, reports, designs for larger suggestions, and a changelog of everything applied live in `$RETRO_HOME` (default `$GREYBEARD_DATA/output/retro/`). Point `$RETRO_HOME` at a private git repo to get history and revert for free. Private lenses go in `$RETRO_HOME/lenses/`.

Needs the bb CLI. Retro's own threads carry `[retro]` and are skipped.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
