# Escaped misses

Outcomes that were wrong and were found later than they could have been, or by a person when a check could have found them. Raw material for the feedback-loop track (`pipeline/03b-feedback-loops.md`).

## Signal
- A problem with earlier work surfacing in this thread: a bug from a recent PR, a human review comment on something the review passed, a validate bug the implementer's tests missed, an on-call ticket traced to a recent change
- The user catching what no check did: "that's wrong", "this already existed", "that's not how I'd say it", "did this ever work?"
- Work declared done with nothing to show later whether it worked: a fix with no signal for recurrence, a performance change with no after number
- The user giving the same answer to the same kind of question they gave in an earlier thread

## How to count
One per miss. Record what was wrong, where it was found (`human review | validate | after merge | production | later thread | user in-thread`), who found it (`user | teammate | check | agent`), and the earliest point it could have been caught. A miss the user caught in this thread also counts under `CORRECTIONS`; here it records where detection happened, not the friction.

## Summary line
`- **Escaped misses ({N}):** {what was wrong} → found in {where} by {who} → catchable at {earliest point}; … | none`

## Typical fix rung
Not on the ladder. These feed `03b-feedback-loops.md`, which proposes a loop (signal, sensor, destination, cadence) rather than a one-time fix.

## False positives
- New information that did not exist earlier (a requirement changed, a vendor changed behavior).
- A miss the agent found itself in the same turn before reporting.
- A judgment call the user decided differently, with no wrong outcome.
