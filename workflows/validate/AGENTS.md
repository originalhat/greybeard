# Validate Workflow

General-purpose QA for a change, done the way a curious human tester would do it. First **check** that the change does what it claims for a real user. Then **explore** at and around the change to find what nobody specified: odd inputs, impatient clicks, interrupted state changes, other roles, and the other places the change's data turns up.

Tested = checked + explored. `review` reads the code. `validate` uses the running software.

A browser is the default for anything with a UI. It is not required. An API is explored over HTTP, and a background job or a model rule through a local console or runner. The persona and lenses are the same either way.

## Directory Structure

```
validate/
├── AGENTS.md                    # You are here
├── PERSONA.md                   # Who the tester is, how they observe, and how they decide something is wrong
├── BROWSER.md                   # Driving bb's browser: headless for agent work, the BB panel for the hand-off
├── pipeline/
│   ├── 01-acceptance-check.md   # Check: each stated criterion, plus the core flow, done for real
│   ├── 02-exploratory.md        # Explore: charter → session/debrief loop → confirm
│   └── 03-breadth.md            # --breadth [N]: split into areas, one child thread each, then merge
├── lenses/                      # Exploratory heuristics: where to look and what to try
├── context/                     # Per-app knowledge: launch, logins, seed data, known quirks
└── templates/
    ├── VALIDATION-REPORT.md     # The printed report
    └── VALIDATION-RUN-RECORD.md # The durable record of charters, rounds, and outcomes
```

## Inputs

Triggered by **`validate <ticket | PR | branch>`**: a Jira ticket URL or ID, a GitHub issue URL, a GitHub PR URL, `<branch-name> in <repo-name>`, or pasted freeform requirements. Also triggered by "qa this", "exploratory test", "bug bash", "try to break this".

- **The change.** From a PR URL, resolve the repo and branch. Otherwise use the branch checked out in the target repo (`in <repo>`, else inferred from the ticket, else the current directory's repo), under `$GREYBEARD_DATA/sources/{repo}/`. Prefer the user's own checkout when it has the branch. Doesn't switch branches. Diff with three dots: `git diff origin/main...HEAD`. The diff tells the tester where to look. It never tells the tester what is correct.
- **The intent.** The ticket, the PR description, or both. Treat them as the author's claims about what users should experience.
- **The target repo's docs**: root `CLAUDE.md` / `AGENTS.md`, plus any `CLAUDE.md` or `README.md` on the path to a touched file.
- **Running software.** Local by default. `--url <base-url>` points at a non-production environment. **Never run against production**, and never open a production console. Exploration creates, edits, and deletes data.
- `--check-only`: run the check and skip exploration (steps 6 to 8). The fast path for re-running after a fix.
- `--stack <top-branch>`: validate a stack of branches, or a batch of tickets built on top of each other, once, from its top branch. See **Stacks** below.
- `--breadth [N]`: for an epic or a large feature, split the change into areas of focus and validate each in its own child bb thread, all at once, then merge them into one report. With N, at most N areas; without it, the parent decides how many the change needs (at most 6). Combines with `--stack`, `--check-only`, and `--rounds` (the cap for each area). Costs roughly one run per area. See **Breadth** below.
- `--area <brief>`: area mode, used only by a `--breadth` parent for its child threads (`pipeline/03-breadth.md`, Area mode).
- **Called from `implement`.** Implement runs this as step 5 of its own pipeline, and again as `--check-only` after its fixes. It passes the app it already launched, and on the re-check, extra criteria: each fixed bug's repro, with the fixed behavior as the expected result. Check them like any other criterion.
- `--rounds N`: the exploration round cap (default 4). `--exploratory` is still accepted; exploration is now the default.
- Tools: `bb browser-automation` for UIs, per `BROWSER.md`; `curl` for HTTP APIs; the repo's local console or runner for jobs and model behavior; a project launch skill (e.g. `run`) or the repo's conventions to start the app; the GitHub MCP for PRs; the `atlassian` MCP for Jira tickets.

## Outputs

- A report per `templates/VALIDATION-REPORT.md`, printed at the end: the check results, then bugs ranked by user impact, then questions for the author, then what was and was not covered.
- A run directory at `$GREYBEARD_DATA/output/validate/{repo}/{YYYY-MM-DD}-{pr{n} | branch}/` with `report.md`, `record.md` per `templates/VALIDATION-RUN-RECORD.md`, and `screens/`.
- Never modifies code and never commits to the repo under test. Its own run directory is committed to the private data repo (step 9).

## Execution

### Model Tiers

- **Check (step 5):** **mid** tier (`${GREYBEARD_ROOT}/workflows/RUNTIME.md`, Model tiers). A careful walk of stated behavior.
- **Charter and debrief (steps 6 and 7b):** **top** tier, the most capable model. Choosing where to look next is the judgment call that makes exploration good.
- **Sessions and confirm (steps 7a and 8):** mid-tier subagents.
- **Breadth split and merge:** **top** tier, the parent. Each area's child thread runs the tiers above for its own steps.

### Steps

These steps are **strictly sequential**. With `--breadth`, steps 5 to 8 run inside the areas instead (see **Breadth** below).

1. **Intake.** Resolve the input to the change, the intent, and a numbered list of checkable criteria. A ticket's acceptance criteria come first. A PR description's claims come next. When neither states checkable behavior, write the core flow as the one criterion: who uses this, and what done looks like for them. Ask only if even that can't be inferred. Read the diff, the repo docs, and `context/APPS.md` for this repo. With `--stack`, number the criteria across the whole stack, grouped under each ticket. For an epic (a parent issue with sub-issues), read every sub-issue that is not canceled too and group the criteria the same way.
2. **Pick the interfaces.** For each surface the change touches, choose how a user, or a caller, meets it:
   - **UI:** the browser, through `bb browser-automation` in headless mode (`BROWSER.md`). Every check and session agent gets `BROWSER.md`.
   - **HTTP API:** `curl` against the local server, with the same auth a real client uses.
   - **Background job, scheduled task, model rule:** trigger it the way production does when you can (enqueue it, call the entry point from the local console or runner). Then observe the result where a user or operator would see it.
   - **Email, SMS, notifications:** the local mail preview or delivery log, never a real send.

   Before you drive anything that sends a message or calls an outside vendor, confirm the local environment routes it to a stub or a sandbox. If you can't confirm that, ask. Stop only if nothing in the change can be exercised locally, and say what it would take (a vendor sandbox, a device, seed data).
3. **Launch.** When `implement` passes a running app, use it. Otherwise use a project launch skill if one exists, else the repo's conventions. Log in with what `context/APPS.md` gives. If it gives nothing, ask once, then propose an `APPS.md` entry in the report.

   Before building an image, starting a stack, or copying a volume, check free disk: `df -g /System/Volumes/Data` on macOS (`df -BG /` elsewhere). Under 20 GB free, don't: other threads' stacks share this disk, and a full one damages the Docker VM for all of them. Say so in one line, launch nothing, and mark the criteria that needed the app `couldn't verify`.
4. **Change map.** Built once by the frontier model, used by every later step:
   - **Surfaces:** where users or callers meet the change, and through which interface.
   - **Entities:** the things the change creates, reads, updates, or deletes, with their key attributes and what they belong to or contain.
   - **States:** any status, lifecycle, or mode the change adds or touches, and the events that move between them.
   - **Data paths:** everywhere the change's data shows up: lists, detail pages, search, reports, exports, emails, admin views, logs, other systems. Search the repo for these. The diff does not show them.
   - **Ecosystem:** outside services, jobs, files, and other apps the change depends on.
   - **Seams** (multi-part changes: an epic, a stack, several surfaces): where one part of the change meets another. An entity one part creates and another reads or counts, a state one part sets and another acts on, a data path that crosses parts. Each seam is a ready charter.
   - **Never and Always:** the rules this change must not break. Draw them from the core capability, from qualities like accuracy and access, and from what would hurt a user most. For example, "a member never sees another member's data" or "a claim total always equals the sum of its lines".
   - **Parity oracle** (a new kind of user or record next to an existing one: dependents next to subscribers, a new plan, a new role): the existing kind's behavior is the oracle for every behavior the requirements don't name. A check that expects a difference cites the requirement it comes from. A difference that no requirement states is reported as a question, not passed as expected. On one PR validate passed "the new kind of patient gets no automatic reply" as expected behavior, though no requirement asked for it, and the product owner reversed it.
   - **Recorded rules.** Run `python3 ${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/domain-context.py <repo> --sources <checkout> <changed files>`. Each `HIGH` rule a user would feel becomes a Never and Always entry, cited by name (`claims.md: claim-processed-email-for-every-paid-claim`); `MED` and `LOW` rules are hypotheses to check, not oracles. Keep its watch-outs and open questions for the charters (`pipeline/02-exploratory.md`). Skip in one line when the repo has no knowledge base.
5. **Check** (`pipeline/01-acceptance-check.md`). Walk each criterion from step 1 as real use, through the interface from step 2. Report each one as pass, fail, or couldn't verify, with what was observed. If the core flow is broken so badly that nothing else can be measured, report now and skip exploration.
6. **Charter** (`pipeline/02-exploratory.md`). Write the backlog of charters from the change map, the check results, and the lenses.
7. **Explore loop** (`pipeline/02-exploratory.md`). Repeat until a stop condition holds:
   - **7a. Session:** a fresh subagent runs the top charters.
   - **7b. Debrief:** follow up on bugs and leads, then reorder the backlog.
8. **Confirm** (`pipeline/02-exploratory.md`). Replay every finding cleanly and decide its scope.
9. **Report and record.** Write the report per `templates/VALIDATION-REPORT.md` and print it. Write the run record per `templates/VALIDATION-RUN-RECORD.md`. Write the record even when nothing was found. A clean run with its coverage listed is useful information. When run by hand on a UI change, open the change's core page in the BB panel for the human (`BROWSER.md`, Hand-off); when `implement` called it, implement does that instead. Commit the run directory to the private data repo: `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "validate: {repo} {run}" output/validate/{repo}/{run}` (screenshots and scratch files are gitignored).

### Breadth (`--breadth [N]`)

One explore loop runs out of rounds before it reaches every corner of an epic. Breadth splits the change into areas a tester could each own: an end-to-end user journey first, else a ticket, a surface, or a risk across surfaces. Each area runs the check and the explore loop in its own child bb thread. Full procedure: `pipeline/03-breadth.md`.

It keeps validate an integration test. Every area tests against the whole change, all of it running together, and follows its own data into other areas' surfaces. The seams where parts of the change meet each get an owner: the journey that crosses them, or a seams area.

- **Before the areas:** the parent runs steps 1 to 4 once, then splits the change map into areas (at most N when given, otherwise as many as it needs, up to 6), with every criterion and every seam in exactly one area, and writes one brief per area.
- **The areas:** child threads in the parent's environment, side by side, all against the one app instance the parent launched in step 3. No area starts its own copy; each gets its isolation from its own browser sessions, logins, and console. Each keeps to its own `qa-{area}-` data and leaves app-wide state alone. Charters that need app-wide state come back marked exclusive.
- **After the areas:** the parent runs the exclusive charters one at a time, then a cross-area debrief and an integration round for bugs that show only where two areas meet, de-duplicates, and writes one report and one record (step 9).

### Stacks (`--stack`)

Every branch in a stack gets its own code review when it is built. Validation runs once, over the whole stack, because users meet the stack's combined behavior, not one layer of it.

- **The layers.** Every local branch whose tip is in `origin/main..<top-branch>`, ordered from the bottom up. When a branch has a PR, the PR's base names its parent; prefer that over guessing from history.
- **The intent.** Each layer's ticket: from its branch name (a Linear `gitBranchName` such as `eng-2424-…` carries `ENG-2424`), else its PR. Criteria are numbered across the stack and grouped by ticket.
- **The change.** `git diff origin/main...<top-branch>`, from the top branch's checkout or worktree. The change map covers the whole stack.
- **Scope.** Step 8 tags each `introduced` finding with the lowest layer whose own diff (`<parent>...<branch>`) touches the code or screen on its repro path: `introduced in <branch>`. The report groups bugs by that branch, so each fix goes to the branch that owns it.

## Components

### Persona (`PERSONA.md`)

The tester's mindset, how they observe, the user personas they switch between, and the oracles they judge against when there is no spec. Every check and session agent gets it. Tune it here.

### Pipeline (`pipeline/`)

- **01-acceptance-check.md**: turning a criterion into real use, and what counts as pass, fail, or couldn't verify.
- **02-exploratory.md**: charters, the session and debrief loop, stop conditions, and confirmation. The round cap and session budget are expected to change as real runs show over- or under-exploring. Tune them there.
- **03-breadth.md**: `--breadth [N]`: splitting into areas, how many when N isn't given, the area brief, spawning child threads, area mode, the rules for sharing one app, and the merge.

### Lenses (`lenses/`)

Generalized exploratory heuristics, one area of risk per file, each with the signals that make it worth running and the interfaces it applies to. See `lenses/AGENTS.md`.

### Context (`context/`)

Per-app knowledge: how to launch, which logins and roles exist, seed data, and known quirks not worth reporting again. The entries are in `$GREYBEARD_DATA/overlays/validate/context/{repo}.md`; see `context/AGENTS.md`.

### Templates (`templates/`)

- `VALIDATION-REPORT.md`: the printed report.
- `VALIDATION-RUN-RECORD.md`: the durable record.

## Notes

- **Judge as a user, not as the code.** An agent may read the diff to find where to look. It may not read the implementation to decide that odd behavior is intended. If the result surprises a user or a caller, that is a finding or a question.
- **Throwaway data only.** Name anything created with a `qa-` prefix so it is easy to find and clean up. List it in the run record. Never use real member data.
- **Severity words are fixed**: `severe` (data loss, wrong money, access to what the user should not see, crash or dead end), `moderate` (wrong behavior with a workaround), `minor` (confusing but correct).
- **Report evidence, not a verdict.** "Two bugs lose typed notes" lets the reader decide. "Not ready to ship" does not.
- Handoff, not fix: a bug worth fixing goes back to `implement`, `review --fix`, or the author.
- `implement` runs this itself for a branch built on `main`. Run it by hand for a stack (`--stack`), for a branch built some other way, or after `implement --no-validate`.
