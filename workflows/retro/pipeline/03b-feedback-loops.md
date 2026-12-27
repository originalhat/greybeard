# Phase 3b: Feedback loops

The feedback-loop track, run by its own subagent (`03-synthesize.md`). Its goal is different from the inefficiency track's: not friction inside a thread, but **misses**, outcomes that came out wrong or were never checked, and the **missing loop** that would have caught them earlier and kept catching them. The output is at most three opportunities per run, each a bigger follow-up the user decides on. Zero is a valid result.

## What a feedback loop is

A mechanism that takes the outcome of work after it is done, without a person remembering to look, and feeds it into whatever produced the work, so the next run is better. It has four parts, and an opportunity names all four:

- **Signal:** the outcome that says whether the work was right (a human review comment, a bug found after merge, an on-call ticket, a rewritten draft, a p95 after deploy, an answer the user always gives the same way)
- **Sensor:** where and how the signal is captured automatically (a script over PR threads, a hook, a step at the end of a skill, a scheduled job)
- **Destination:** what it changes (a lens, a golden case, a skill default, a test, a runbook, a voice profile, a memory, a hand-off checklist item in `$GREYBEARD_DATA/overlays/checklists/` when the miss was a step the human had to take outside the code)
- **Cadence:** when it runs (every merge, every run of a skill, weekly)

Loops that already exist, so do not propose them again; a loop that exists but never runs, or whose output nobody reads, is a fair opportunity and often the cheapest:

- `review --calibrate` (human review threads vs. run records → lens and reviewer-prior proposals) and `review --backtest` (golden set of known bugs → catch rate per lens)
- `improve status` (production p95 after merge), improve's backlog and patterns
- `on-call capture` and `curate` (resolutions → runbooks), `harvest knowledge` (threads → domain records)
- retro itself, including re-checks of `handed-off` suggestions

Read the workflows' `AGENTS.md` under `${GREYBEARD_ROOT}/workflows/` for any newer ones before proposing.

## Inputs

- The summaries file. The richest lines: `ESCAPED-MISSES`, then `CORRECTIONS`, `UNVERIFIED-CLAIMS`, `PUSHBACK-HANDLING`, `COMMS-REWRITES`, `CLARIFYING-QUESTIONS` (the same answer every time), and `SKILL-FOLLOW-UP`.
- The state copy: past suggestions whose fix was accepted but whose pattern came back (the fix did not hold, so a check that keeps running may be what is missing), and past opportunities with their status.
- Optional corroboration from `$GREYBEARD_DATA/output/`: `code-review/{repo}/calibration.md`, `validate/` run records, `on-call/` audit logs, `improve/{repo}/state.json`, `code-review/golden/`. Read them to see whether the signal already exists somewhere and just goes nowhere; do not mine them for new misses outside the window.

## 1. Find the misses

A miss is one of:

- **Escaped:** found later than it could have been (in human review, in validate, after merge, in production, in a later thread)
- **Caught by a person:** the user was the sensor, catching what a check could have (a wrong claim, a draft in the wrong voice, a pre-existing bug reported as new)
- **Never measured:** work shipped with no way to know whether it worked (a fix with no signal for recurrence, a performance change with no after number)
- **Same answer every time:** a decision the user makes the same way across threads that is still asked, or still guessed wrong

For each: what was wrong, where and by whom it was found, the earliest point it could have been caught, and what it cost.

## 2. Group by the sensor that would catch them

Misses that one sensor would catch are one opportunity, even when they look different on the surface (two bugs of different kinds that a human reviewer both caught after the bot passed the PR are one calibration gap). Name the opportunity by the miss, not the mechanism.

## 3. Check what exists

- The loops above, and the skills and workflows that own the moment the miss happened. If the destination exists and only the sensor is missing, say so; that halves the size.
- The state copy: never re-propose a `rejected` opportunity. For a `proposed` or `deferred` one, return fresh evidence under its id instead of a new one.

## 4. Design the loop

Fill in signal, sensor, destination, and cadence. Then:

- **Payoff:** what gets better over time and how a later retro would see it (fewer escapes of this kind per ten threads, the user stops rewriting drafts in this voice, review catch rate on these cases). A loop with no measurable payoff is not ready.
- **First step:** the smallest thing that proves the loop is worth building, usually a script or a query over data that already exists that counts the signal for the last few weeks. Not the whole build.
- **Size:** `medium` (a day or two) or `large`. Anything smaller is probably an inefficiency fix; leave it to the other track.

## 5. Choose at most three

Rank by payoff: how often the miss recurs, what one miss costs, how much earlier the loop moves detection, and whether the signal already exists. Keep at most three. Below the bar, it goes to observations:

- evidence in two or more threads, or one miss that cost real money, time, or trust (a bug that shipped, a wrong claim the user acted on)
- a sensor that runs without a person remembering; "the agent should double-check" is not a loop

## 6. Verify the evidence

For each opportunity kept, open the top two evidence threads yourself (`bb thread log <id> --format minimal --all`, only the region around the cited event) and confirm the miss happened as described and where it was found. Quote the user where their catch is the evidence. Drop what does not survive.

## 7. Return

Opportunities with provisional ids (`O-new-1`, …), each in the full Details shape of `templates/OPPORTUNITY.md`, then observations (misses below the bar) with their magnitude lines. Write nothing to `$RETRO_HOME`; the parent assigns ids and records state.
