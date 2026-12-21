# Opportunity

A feedback-loop opportunity from `pipeline/03b-feedback-loops.md`: a miss, and the loop that would catch the next one. Like a suggestion it has a **card** for the final message and the walkthrough and **details** for the report. Unlike a suggestion it is never applied by retro; approving one writes a design note and offers a ticket.

## Card

```markdown
### {id} · {The miss in plain English} · {medium | large} · {❓ | 📝 | ⏸️}
{Two to four sentences. The miss: what kept going wrong, where it was caught and by whom, counts in words. The loop: what would notice it and what it would change. First step: the smallest thing that proves it is worth building.}
```

- The header names the miss, not the mechanism. "Review keeps passing PRs that humans then flag for N+1s" beats "Calibration ingestion job".
- Status is one emoji: ❓ needs input, 📝 designed (note written, ticket if one was opened), ⏸️ deferred.
- Never more than four sentences.

## Details

```markdown
{card header}
{card paragraph}

{size} · feeds back into {destination workflow or system} · {complements S-… | none}

**The miss:** {affected}/{reviewed} threads · {nonzero counts, in words} · {cost: minutes lost, a shipped bug, a rewritten draft}
{One to three sentences anchored on the worst instance: what was wrong, where it was found, the earliest point it could have been.}

**Today:** {What feedback exists now and why it is too late, too manual, or missing.}

**The loop:**
- Signal: {the outcome that says whether the work was right}
- Sensor: {where and how it is captured without a person remembering}
- Feeds back into: {the lens, golden case, skill default, test, runbook, or memory it changes}
- Cadence: {when it runs}

**Payoff:** {What gets better over time, and the count a later retro would see move.}
**First step:** {The smallest spike that proves it: usually a script or query that counts the signal over existing data.}

**Evidence:**
- {thread id} "{thread title}": {one line; the user's words quoted when their catch is the evidence}

**Before you decide:** {existing loops it extends, data it needs that does not exist yet, overlaps} | none
```
