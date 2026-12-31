# Misread instructions

The same step done wrong by different runs.

## Signal
Demoted verdicts with the same cause; a wrong flag or command then retried; a report that departs from its format; a skipped step; work redone because the order was unclear.

## How to count
One per run that got a given step wrong. Name the file and the sentence it read.

## Summary line
`- **Misread ({N}):** {file} "{sentence, short}": {what the run did}; …`

## Typical fix rung
3 for a script that can refuse or print the right form; 5 for rewording. Rewrite the sentence that misleads; don't add a second copy of it.

## False positives
- A demotion where the source really didn't say it. That is the check working.
- One run on a different model.
