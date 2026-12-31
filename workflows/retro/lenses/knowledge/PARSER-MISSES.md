# Parser misses

Records written in a shape the scripts don't read.

## Signal
`knowledge.py build` listing anything under "not indexed"; a question or rule that `next`, `get` or `file` doesn't return although the file holds it; blank domain, priority or status where the file has one.

## How to count
One per entry missed, grouped by the format that caused it.

## Summary line
`- **Parser misses ({N}):** {format} in {file kind}: {n}; …`

## Typical fix rung
3: a parser change with a test that holds the format. If only one or two entries use it, fix the entries instead.

## False positives
- Removed or superseded rules, which are ranked down on purpose.
- Sections skipped on purpose (change logs).
