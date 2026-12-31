# Dead sources

Sources the answer runs keep paying for that never settle anything.

## Signal
`sources_tried` in `question-attempts.json` against `settled_by`; run reports listing a source as searched and empty.

## How to count
Per source: questions that tried it, questions it settled, and whether it failed to connect. A source with 20 or more tries and none settled, or unreachable in two runs, is a finding. Count by kind of question: a source can be useless for intent and good for facts.

## Summary line
`- **Sources:** {source} tried {n}, settled {n}; …`

## Typical fix rung
3: say in the run instructions which questions try it, or add to the sources overlay's notes how to query it.

## False positives
- A source that was down. That is a broker or connector failure.
- A source added recently, with few tries.
