# Index misses

Searches that don't find what is recorded.

## Signal
Misses in `knowledge.py eval`; a run or `/ask` that tried several wordings, or read files directly, to find an entry that exists; an answer "from code" for something a record covers.

## How to count
One per search whose target was not in the top 3, with the words used and the entry it should have found.

## Summary line
`- **Index misses ({N}):** "{words}" wanted {id}; …`

## Typical fix rung
3: a synonym or a ranking weight. The eval set is how the index is measured, so it is not tuned here.

## False positives
- A miss because nothing is recorded. That is a gap, not a ranking fault.
