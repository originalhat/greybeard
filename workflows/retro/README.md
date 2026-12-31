# Retro

A retrospective on how the agent has been working. It reads recent bb threads and looks for two things: inefficiencies (where you had to correct, steer, retry, or wait), each with the most deterministic fix for the recurring pattern, and up to three feedback-loop opportunities (misses that were caught late or by you, and the mechanism that would catch the next one). It is the feedback loop for every other workflow in this repo.

```
retro
retro --days 7
retro --report-only
retro --ooo
retro walkthrough
retro apply S-…
retro reject S-… "<why>"
retro rollback S-…
retro status
retro knowledge
retro knowledge --report-only
```

`retro knowledge` is a nightly, hands-off retro over knowledge extraction only, started by the nightly answer run. It applies at most one small change a night (four in any 7 days) inside a scripted fence, checks each a week later, and rolls back the ones that made things worse. See [`KNOWLEDGE.md`](KNOWLEDGE.md).

## How it works

1. **Gather** the threads since the last run (or the window you give)
2. **Summarize** each thread against the [lenses](lenses/): corrections, steers, tool failures, waiting, scope drift, unverified claims, and more
3. **Synthesize** in two independent subagents:
   - **Inefficiencies:** recurring patterns, each with a quantified cost (count, minutes lost) and a proposed fix at the most deterministic rung available: config and tooling first, then structure, skill mechanics, memory, and prose rules last
   - **Feedback loops:** at most three misses, each with the loop that would catch it (signal, sensor, where it feeds back, cadence) and a first step
4. **Report** every suggestion with its before and after impact, placed on a value by confidence 2x2
5. **Apply.** High-confidence fixes that are local and reversible are applied during the run and reported with a rollback. The rest are walked one at a time for your approval. With `--ooo` (you're out of office) it never asks. It applies what passes a stricter bar (no guardrail loosened, one change per file) and leaves the rest for your first walkthrough back, which opens with what changed while you were out. An approved feedback loop gets a design note and a line in the retro backlog (or a ticket, if you ask); building it is a separate follow-up.

## Output

State, reports, designs for larger suggestions, and a changelog of everything applied live in `$RETRO_HOME` (default `$GREYBEARD_DATA/output/retro/`). Point `$RETRO_HOME` at a private git repo to get history and revert for free. Private lenses go in `$RETRO_HOME/lenses/`.

Needs the bb CLI. Retro's own threads carry `[retro]` and are skipped.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
