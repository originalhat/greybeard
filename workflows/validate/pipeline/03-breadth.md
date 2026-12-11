# Breadth

`--breadth [N]` splits a large change into areas of focus (up to N when given, otherwise as many as the change needs) and runs validate on each one in its own bb thread, all at once. Each thread does the full check and explore loop for its area. The parent then merges the results and writes one report.

On an epic, a stack, or a feature that spans several surfaces, a single explore loop runs out of rounds before it reaches every corner. Breadth spends more to cover more: N loops, each with its own round cap.

**Breadth must not turn into N separate unit tests.** Validate's value is testing the change as users meet it: all of it at once, against the rest of the app. Every area runs against the whole change, never against one ticket on its own. An area owns a starting point, not a fence. The places where one part of the change meets another, the **seams**, get an owner of their own, and the merge looks across areas before it reports.

## Where it fits

- The parent runs steps 1 to 4 once: intake, interfaces, launch, and the change map.
- The areas replace steps 5 to 8. Each area checks its own criteria, then charters, explores, and confirms.
- The parent runs the exclusive phase and the merge (below), then step 9 once over the merged results.
- `--rounds N` is the cap for each area. With `--check-only`, the areas split the check and skip exploration.

## Split (top tier, the parent)

An area is a part of the change one tester could own: a user journey, a ticket, a surface, or a risk that runs across all of them. Split in this order:

1. **By user journey, end to end.** What one kind of user does from start to finish, even when that crosses several tickets or surfaces. A journey area tests the integration by design, so prefer it.
2. **By ticket**, when the intent is an epic or a stack and its tickets are separate features. Each sub-ticket is an area, or a group of small related ones.
3. **By a risk that crosses surfaces**: access across roles (`ROLES-AND-ACCESS`), the data's trail through reports, exports, and other systems (`FOLLOW-THE-DATA`), or outside dependencies (`ECOSYSTEM`). Use one only when the change map shows that risk on several surfaces.

**Seams.** Before splitting, list the seams from the change map: an entity one part creates and another reads, edits, or counts; a state one part sets and another acts on; a data path that starts on one surface and ends on another; a role or setting one part adds and another must respect. Every seam needs an owner:

- When the split is by journey, each seam belongs to the journey that crosses it.
- Otherwise, with two or more areas, one area is the **seams area**: it owns the seams, the cross-ticket journeys, and the Never and Always rules that span tickets, and it favors `FOLLOW-THE-DATA`, `STATES-AND-TRANSITIONS`, and `ENTITIES-AND-CRUD` across parts. It counts toward N.

Rules:

- Every criterion belongs to exactly one area.
- Every seam and every Never and Always rule has exactly one owner. Any area may still report a break it sees.
- Two areas that would explore the same screens with the same data are one area. When the change map has fewer real areas than N, use fewer and say why in one line. One area is a normal run.

**How many, when no N is given.** The parent decides from the change map. Start from the split above: one area per end-to-end journey, or per ticket that is a feature of its own, plus the seams area when the split is by ticket. Then size it:

- Merge an area that a single explore loop would finish in one or two rounds into its nearest neighbor.
- Split an area whose backlog would run past its round cap, along a journey or a ticket boundary.
- Add a cross-surface risk area only when that risk shows on three or more surfaces.
- Stay at or under 6. More areas than that load the one shared app and leave the merge too much to read. When the change still needs more, raise `--rounds` instead and say so.
- When it comes to one area, run a normal validate and say why in one line.

Write the full change map to `{run dir}/change-map.md`, so every area can see what lies outside its slice. Then write each area's brief to `{run dir}/areas/{k}-{slug}/brief.md`:

```markdown
# Area {k}: {name}

- **Focus:** {one sentence: what this area covers, and the risk it looks for, in user terms}
- **Criteria:** {the criteria from intake, with their numbers and text}
- **Change map slice:** {the surfaces, entities, states, and data paths in scope}
- **Owns:** {the Never and Always rules this area answers for}
- **Seams:** {each seam this slice touches, and whether this area owns it}
- **Lenses to favor:** {lenses whose signals show in this slice}
- **Other areas:** {each other area, one line each. Follow your own data into their surfaces; don't explore their features on their own terms}
- **Data prefix:** qa-{slug}-
- **Logins:** {roles and seed logins this area uses}
- **App:** {base URLs, console command, interfaces}. The run's one app instance, already running. Use it. Don't launch another copy, and don't restart, migrate, or reseed this one.
- **Rounds:** {cap}
- **Change map:** {run dir}/change-map.md
- **Area dir:** {run dir}/areas/{k}-{slug}/
```

Print the split before spawning: `Breadth: {N} areas ({asked for N | chosen: one-line reason}) · {name} ({n} criteria) · {name} ({n} criteria) · …`

## Spawn

Each area runs in its own child bb thread, in the parent's environment so it sees the same checkout and the same app. Write each prompt to `{area dir}/prompt.md`:

```
Run greybeard's validate workflow in area mode: `validate --area {area dir}/brief.md`.
Greybeard root: {GREYBEARD_ROOT}. Follow {GREYBEARD_ROOT}/workflows/validate/AGENTS.md and {GREYBEARD_ROOT}/workflows/validate/pipeline/03-breadth.md (Area mode, Sharing one app).
```

Then start them all at once:

```sh
bb thread spawn --project "$BB_PROJECT_ID" --parent-self --environment "$BB_ENVIRONMENT_ID" \
  --title "validate area {k}: {name}" --prompt-file {area dir}/prompt.md --json
```

- Always pass `--environment`. Without it the child gets a fresh worktree of the default branch, which does not have the change.
- List the children once, as `@thread:<id>` mentions, so the human can watch them.
- Wait on each with `bb thread wait <id> --timeout 4h`. They run side by side, so waiting on them one after another costs nothing. When one ends with `App down`, check the app, restart it if it really is down, and tell every area that stopped to carry on (Sharing one app).
- Outside bb (no `bb` on PATH, or no `BB_THREAD_ID`), run each area as a background subagent with the same prompt (`${GREYBEARD_ROOT}/workflows/RUNTIME.md`, Subagents). A subagent that can't start its own subagents runs its sessions itself, each in a fresh section of its work.
- When a child fails or stops, its criteria become `couldn't verify` with the reason, and its backlog goes under **Not covered**. Don't rerun it unless the human asks.

## Area mode (`--area <brief>`, in the child)

The child runs the normal pipeline, scoped to its brief:

- **Skip steps 1 to 4.** The brief and the change map are the intake. Use the app instance the brief names (Sharing one app).
- **Step 5** checks only the brief's criteria.
- **Steps 6 to 8** charter, explore, and confirm from the brief's slice. The app has the whole change in it, so test with it all on. Follow your own data wherever it goes, including into another area's surfaces: a record your slice creates that shows up in another part's list, report, or rule is yours to check there. What isn't yours is another area's feature on its own terms. A lead like that is a **handoff**. Write it down and don't chase it.
- **Seams you own** get charters of their own (`02-exploratory.md`, Charter): combine your slice with the part on the other side of the seam, and look for the two parts disagreeing.
- **Number** findings `A{k}-{n}` so they stay unique across areas.
- **Instead of step 9**, write `{area dir}/results.md` in the shape below and keep screenshots in `{area dir}/screens/`. Print no report, open no hand-off, commit nothing. End with one line: `Area {k} done: {N} pass · {N} fail · {N} couldn't verify · {N} bugs · {N} questions`.

```markdown
# Area {k} results: {name}

## Check
{the check output, per 01-acceptance-check.md}

## Findings
{per finding: id, impact heading, repro from a clean start, expected vs. observed, severity, lens, oracle, confirm result, scope, screenshot path}

## Questions
## Couldn't reproduce
## Pre-existing

## Handoffs
{leads that belong to another area: what was seen, and where}

## Touched
{the entities, states, and surfaces this area's findings and leads involved, one line each, so the merge can spot two areas meeting}

## Exclusive
{charters that need app-wide state, and what each would change}

## Coverage
Explored: … · Worked as expected: … · Not covered: …

## Rounds
{per the run record's Rounds section; stopped because …}

## Data created
{each `qa-{slug}-` record}
```

## Sharing one app

**One app instance for the whole run.** The parent launches it once (step 3), and every area, the exclusive phase, and the integration round use it: the same base URL, the same server, the same database. A second copy would cost memory and startup time for every area, could run a different build, and would hide the bugs that show only when everything runs together. So an area never starts its own server, port, worktree, Docker stack, or database, even when it could.

**Separate sessions, not separate apps.** An area gets its isolation from sessions:

- Its own browser session (`../BROWSER.md`), opened and closed by the area. Open a second one when a charter needs two users or two roles at once, and sign in to each separately.
- Its own cookies or tokens for HTTP requests.
- Its own console or runner process when it needs one, pointed at the same database.

Never end someone else's session. Signing a shared seed user out everywhere, changing its password, or revoking its tokens logs every other area out too. Those are app-wide state (below).

**When the app is down.** Don't start one. End the turn with `App down: {what you saw}`. The parent checks it, restarts the one instance if it really is down, and tells each waiting area to carry on with `bb thread tell`.

Inside an area, exploration sessions (`02-exploratory.md`, Session) still run one at a time. Across areas they run side by side, so each area keeps out of the others' way:

- **Own data only.** Create what you test with your area's prefix. Edit or delete only records with that prefix. Reading anything is fine.
- **No app-wide state.** Don't change app-wide settings, feature flags, the clock, a shared seed user's role, permissions, password, or sign-ins, or other shared config. Don't reseed, reset, or migrate. Don't drain or clear shared queues. A charter that needs any of these goes under **Exclusive** in your results, with what it would change.
- **Counts and lists.** Other areas' records show up in shared lists and totals. Filter by your prefix, or compare before and after on your own records. When a count moves and nothing of yours changed, treat it as another area's work and list it as a lead. The parent replays it alone before anything is reported.
- **Load.** If requests start timing out under the combined load, note it as a lead, not a bug.

## Exclusive phase and merge (top tier, the parent)

When every area is back:

1. **Exclusive phase.** Run every **Exclusive** charter one at a time, as normal sessions (`02-exploratory.md`, Session). In the same phase, replay any lead an area flagged as possible interference from another area, with nothing else running. Confirm what they find. Then put back any app-wide setting the phase changed.
2. **Cross-area debrief.** Read all the results side by side, the way the debrief reads one round (`02-exploratory.md`, Debrief), looking for the integration bugs no single area could see:
   - Findings or leads from two areas on the same entity, state, or data path (each area's **Touched** list). Two odd results in two places are often one bug at a seam.
   - Seams no area's coverage reached, or reached only from one side.
   - Handoffs. Drop one the owning area's coverage already covered.
   Turn what is left into charters that combine two areas' parts, and run them as an **integration round**: one session at a time, up to two sessions of about 40 actions each, after the exclusive phase so nothing else is running. Confirm what they find. Whatever doesn't fit goes under **Not covered**.
3. **De-duplicate.** Two findings with the same user impact on the same path are one. Keep the clearer repro and name both areas.
4. **Renumber** into the report's single sequence: criteria in intake order, then bugs ranked by user impact across all areas, then the rest.
5. **Report and record** (step 9), per the templates' breadth rules. The commit includes each area's `brief.md` and `results.md`.

Leave the child threads in place. The report links each one.
