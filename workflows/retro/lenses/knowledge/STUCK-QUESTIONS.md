# Stuck questions

Questions picked again and again that end where they started.

## Signal
`no-change` or `partial` outcomes for a question that an earlier run also tried; the same "searched" list twice in its Evidence gathered.

## How to count
One per question tried twice or more with nothing new. Note what would have to change for it to move: a new source, a person, production data.

## Summary line
`- **Stuck ({N}):** {Q-id} ×{tries}, needs {what}; …`

## Typical fix rung
3: a queue heuristic (longer cooldown after two empty tries, park by kind).

## False positives
- A retry because the question's text changed.
- A `needs-data` question coming back once the broker is up.
