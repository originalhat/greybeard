# Broker failures

Lookups through the broker that don't come back usable. Read from the answer runs' own logs, never from the broker's thread.

## Signal
`broker.sh ask` exits: 3 unavailable, 4 refused by the PHI check, 5 timed out, 6 requests used up; replies with `status: refused` or `failed` and their `limits` line.

## How to count
One per request, by kind (the exit or status) and source.

## Summary line
`- **Broker ({N} of {asked}):** {kind} on {source} ×{n}; …`

## Typical fix rung
3 to 5: how the run words a request, or a note in the sources overlay. What the broker may run and the PHI rules are frozen.

## False positives
- Signed out overnight. That is expected; report the queue's age instead.
- A correct refusal of something it may not run.
