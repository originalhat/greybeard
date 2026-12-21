# Implement Workflow

Turns a ticket or a set of requirements into working, tested, reviewed, and validated code on a branch: test-first, then code review and QA on the same commit, one fix pass, a review of only the fixes, and one list of decisions for the human at the end.

## Directory Structure

```
implement/
├── AGENTS.md                  # You are here — the whole pipeline lives in this one file
└── templates/
    └── AGENT-SUMMARY.md       # Point-of-record summary attached to the Linear ticket (step 10)
```

No lenses of its own. Steps 5–7 reuse `code-review`, `review-fix`, and `validate` unmodified.

## Inputs

Triggered by **`/implement <ticket-or-requirements>`**, optionally **`in <repo>`** and/or **`--worktree`** (work in a sibling git worktree with its own local stack, step 1) and/or **`--base <branch>`** (with `--worktree`, start the new branch from this branch instead of `main`, for stacked work) and/or **`--skip-ui`** (no render check, and validate drives no browser, step 5) and/or **`--no-validate`** (skip validate, step 5) and/or **`--pr`** (push and open a draft PR in step 9) or **`--turbo`** (a quick local prototype to try an idea; see **Turbo mode**, which replaces steps 2-11).

- A Linear issue URL or identifier (`PROD-1234`), a JIRA ticket URL (`https://<your-org>.atlassian.net/browse/ER-1477`) or bare ticket ID, a GitHub issue URL, or pasted freeform requirements. Or a list of any of these, worked one at a time (see **A list of issues**).
- The target repo: explicit `in <repo>`, else inferred from the ticket, else the current working directory's repo.
- The `Linear` MCP for Linear issues, the `atlassian` MCP for JIRA tickets, `gh` for GitHub issues. None is needed for freeform requirements.

## Outputs

- A branch, local only, holding:
  - One implementation commit covering the tests and the code together (or a small number, if the requirements naturally split into independent pieces).
  - Step 6's fix commits: `review-fix`'s own auto-fix commit, one commit per validate bug fixed, and one commit for the recommendations it took.
  - `review-fix`'s commits from step 7, if the fixes needed any.
- A review run record and, unless validate was skipped, a validate report and run record, each in its usual place under `$GREYBEARD_DATA/output/`.
- A closing summary that is one list (step 8): what changed, the decisions taken on the human's behalf, what needs them, what was **not built**, and what was not fixed.
- For a Linear issue, an `agent-summary.md` attached to the issue as the point of record (step 10).
- No push and no PR unless `--pr` was passed. With `--pr`, the branch is pushed and a draft PR is opened with a short Description + Visuals body (step 9). Otherwise the branch stays local until the human decides it's ready.
- With `--worktree`: the worktree path, and when the repo provides a per-worktree stack, its app URL and the teardown command. The worktree and its stack are left running for the human.
- With `--turbo`: instead of all the above, one `Prototype: ` commit, no tests, no review or validate records, and the short summary in **Turbo mode**.

## Execution

These steps are **strictly sequential** — later steps depend on earlier ones actually finishing, not just starting.

**Ask early or not at all.** The human almost always takes the agent's recommendation after review and QA. So the run stops mid-way only for a question that changes what gets built (steps 1 and 2). Everything else is decided in step 6 and listed in step 8. On care_platform 2423, 4 of 5 mid-run answers were review `ask-user` items. The commits they caused produced 2 of validate's 3 bugs and a 28-minute re-review.

### Who does what

The main thread orchestrates and never edits the target repo's code. One **implementer** subagent writes the code and makes every later fix, so whoever fixes a finding knows why the code is the way it is. Review and validate agents are always separate from it: nothing that judges the code wrote it.

- **Launch** it once, after step 1, as a general-purpose subagent named `implementer`, on the **top** tier with the model named explicitly (`model: opus` in Claude Code, where unnamed subagents default to Sonnet), in the foreground (wait for its hand-back), and keep it addressable so later steps can send it follow-ups (`${GREYBEARD_ROOT}/workflows/RUNTIME.md`, Subagents). Brief it with this file's steps 2-4 and Notes, the ticket's full text and criteria, the checkout or worktree path, the branch and base, the flags, and anything the human has already answered. It works only from that path.
- **It hands back** either step 2's scope questions with nothing built, or, after step 4: the evaluated SHA, each behavior from step 2 with its test, the tests run and their result, the design choice and the alternative not built, and the small gaps it decided. The main thread keeps this for steps 8 and 10.
- **Every fix goes back to it**, as a follow-up message to `implementer`: answers to scope questions, step 6's fix list, step 7's fixes, step 11's answers. Each message says what to fix, why, and the commit shape; the reply is the new SHAs and the tests run. If it thinks a fix is wrong, it says so instead of making it, and the main thread lists that under **Decisions I made** or **Needs you**.
- **If it can't be reached** (a restarted session, a resumed run, or an agent that can't resume a subagent), launch a new `implementer` with the original brief, its last hand-back if known, and `git log origin/<base>..HEAD`, then send the fix.
- **When this run can't launch agents of its own**, do the implementer's work in place and say so in the summary.

### A list of issues

Given more than one issue, work them one at a time, in the order given. Each runs this whole pipeline, steps 1-10, before the next starts, with its own implementer (`implementer-<ticket>`) and its own review and validate agents. Nothing from one issue's agents carries into the next.

- Each issue gets its own branch from `main` (with `--worktree`, its own worktree). Stack it on the previous issue's branch, as `--base` would, only when the human asks or the issue needs that one's code to build at all; say which in its summary. A stacked issue does not start while the issue under it has anything under **Needs you**: print that issue's list, wait for the answers, and commit what they change, because an answer that changes the base after its child is built forces a restack.
- Scope questions (steps 1 and 2) still stop the run when that issue reaches them.
- Hold each issue's step 8 list and print them all together at the end, under one heading per issue, numbered straight through so any item can be answered by number. An answer goes to the implementer of the issue it belongs to (step 11).

### Turbo mode (`--turbo`)

For trying an idea, not shipping it: the fastest path to something the human can click or call. Step 1 runs as written (including `--worktree` and `--base`); everything after it is replaced by this section.

- **No stops.** No scope questions. Pick the most likely reading of the idea and build it; each guess goes under **Assumptions**. Stop only when the input has nothing buildable in it.
- **No code review.** Not the `review` pipeline, not `review --fix`, not a self-review pass, even though **Review each branch** says otherwise; a prototype is reviewed when it's hardened.
- **The main thread builds it in place.** No implementer, review, or validate agents. Read the repo's `CLAUDE.md`/`AGENTS.md` and copy the nearest existing pattern; skip `domain-context.py`.
- **No tests.** Don't write them and don't run the suite. Shortcuts are allowed (hardcoded values, a missing edge case, no permission check, a stubbed external call, a local migration) as long as each one is listed under **Shortcuts**. Never touch production, real credentials, or a service that reaches real people (email, SMS, payments); stub those.
- **One smoke check** that the core of the idea works: for a UI change, load the main page once and take one screenshot as step 5's render check does (skipped with `--skip-ui`); otherwise one HTTP call or console snippet down the main path. If it fails, fix and retry, at most twice, then report what's broken.
- **One commit**, subject starting `Prototype: ` (`Prototype: Show claim totals on the member page`). That prefix is how a later run recognises the branch.
- **Never pushed.** `--pr` is refused with `--turbo`, and nothing goes to Linear (no `agent-summary.md`).
- **Closing summary**, the whole report:

```
## Prototype ready
{1-2 sentences: what to try and where} · {app URL, or the command to run} · {screenshot path}

## Assumptions
1. {the reading picked, in user terms}

## Shortcuts
- {what was faked or skipped, one line each}

Say a number to change an assumption, or run `implement <same input>` without --turbo on this branch to harden it.
```

- A numbered answer: the main thread changes it in place and adds one more `Prototype: ` commit. No review.
- **Hardening.** `implement` without `--turbo` on a branch whose commits start `Prototype: ` resumes it (step 1) and treats the prototype as a draft: step 2 lists the behaviors it already shows and its **Shortcuts**, and the implementer writes each behavior's test, confirms it fails with that code reverted to `origin/<base>`, replaces every shortcut, and commits the real change with a normal message. Steps 5-11 then run as usual. With `--worktree`, the summary adds the worktree path, app URL, and teardown as step 8 does.

### 1. Intake

- Resolve the input:
  - Linear issue → `mcp__Linear__RetrieveEntities` with `entities: [{type: "Issue", id: "<ID>"}]` and `selectByType.Issue`: `identifier, title, description, gitBranchName, status, assignee, parentIssue, project, attachments, comments` (`true` each). Field names differ from the old `get_issue`: `parentIssue` not `parent`, `status` not `state`, Project `milestones` not `projectMilestones`. When unsure of a name, `DescribeEntityTypes` first. A bare `ABC-123` ID is Linear unless it is an `ER-` ticket or the Linear lookup misses, then try JIRA.
  - JIRA ticket → `mcp__atlassian__getJiraIssue` (same pattern as `triage`) for title, description, acceptance criteria, linked issues.
  - GitHub issue → the GitHub MCP issue tool (fallback: `gh issue view {url} --json title,body`).
  - Freeform text → use as-is; if there's no clear, checkable behavior in it, ask before proceeding rather than inventing scope.
- Resolve the target repo (see Inputs). Without `--worktree`, work in its existing checkout. With `--worktree`, see the worktree section below and skip the next bullet.
- Check the current branch. If it's `main`/`master`, create a new branch: the Linear issue's `gitBranchName` as-is (Linear links the branch and its PR to the issue from that name), else the ticket ID or a short slug of the requirement (`er-1477`, `dark-mode-toggle`). If already on a feature branch, continue on it — this supports resuming a half-finished implementation rather than starting over.

#### With `--worktree`

The main checkout is never switched, edited, or used to run this branch's tests; other work may be running from it.

- Branch name as above (the Linear `gitBranchName`, else the ticket ID or a slug). Worktree path: a sibling of the main checkout named `<checkout-dir>-<suffix>`, where the suffix is the ticket number (`care_platform-2139`), else the branch name without its `d/` prefix. It must stay under `$HOME` so the Docker VM can mount it.
- Base: `--base <branch>` if given, else `main`. If that path already exists on that branch, resume in it. Otherwise `git -C <main checkout> fetch origin <base>`, then `git -C <main checkout> worktree add --no-track -b <branch> <path> origin/<base>`, or `git -C <main checkout> worktree add <path> <branch>` when the branch already exists locally. `--no-track` keeps the new branch from treating the base as its upstream.
- With `--base`, the branch is stacked: review (steps 5 and 7) and the reviewed-SHA check cover `origin/<base>..HEAD` only, not the parent's commits; validate is left for the whole stack (step 8); and the draft PR (step 9) targets `<base>` instead of `main`. `git worktree` and `docker` commands need the shell sandbox off; inside it, checkouts come out half-written.
- Copy untracked agent instruction files that git leaves behind, `CLAUDE.local.md` today, from the main checkout into the worktree when the worktree lacks them, then read them as step 2 would.
- If the repo has an executable `bin/worktree-setup`, run it from the worktree and keep the app URL it prints. Warnings in its output are fine; a non-zero exit stops the run with its output in the summary. If the script doesn't exist, carry on with a bare worktree and the repo's usual test conventions.
- From here on, every step runs from the worktree path: edits, tests, commits, review, the render check, validate, and the push.
- A shell sandbox can keep the main repo's `.git/worktrees/` read-only (Claude Code's does for worktrees this session didn't open), so every git command in the worktree that writes (`add`, `commit`, `stash`, `rebase`, `reset`, `checkout`, `fetch`, `push`) runs with the sandbox off (`dangerouslyDisableSandbox: true` in Claude Code) on the first call, alone, not chained. Pass the same to fixer and gate agents that commit. Reads (`status`, `diff`, `log`, `show`) stay in the sandbox.

### 2. Investigate (implementer)

- Before writing anything: read the target repo's own `CLAUDE.md`/`AGENTS.md`, if present. Its testing framework, conventions, and style rules override generic defaults.
- If the branch holds `Prototype: ` commits from a `--turbo` run, harden them as **Turbo mode** says: the prototype is a draft to cover with tests and clean up, not finished work.
- Locate the relevant files, existing tests, and existing patterns for this kind of change.
- **Domain knowledge.** Run `python3 ${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/domain-context.py <repo> --sources <checkout or worktree> <the files you located>`. Its rules are constraints: a behavior that would break one is a scope question unless the ticket asks for the change, and then it's a decision in step 8 ("changes the recorded rule X"). Its watch-outs are risks to cover with a test. A rule marked `Stale?`, or a file with many commits since extraction, is a hint, not a fact; check the code. An open question whose answer changes what gets built is a step 2 question; up to three others that the change touches go to step 8 under **Domain questions**. Say in one line when the repo has no knowledge base.
- Identify every distinct behavior the ticket/requirements imply. This list is what step 3 iterates over.
- If investigation surfaces a requirement that conflicts with existing behavior, or an acceptance criterion with two readings that lead to different features, stop and hand the questions back — don't guess and build the wrong thing. The main thread asks the human every such question in one message and sends the answers back. Smaller gaps (copy, an empty state, a narrow screen, who else can see it) are not questions: pick the smallest reasonable answer, build it, and list it in step 8 as a decision.
- **Is a new path needed at all?** Before choosing a design, check two shapes. A ticket that builds a way for data to reach another system ahead of time (a sync, a backfill, a nightly reconcile, event listeners): when does the receiving side first need the data? If it is at the moment of a user action, can the caller create or fetch it then, through a path that already exists? A ticket that adds a second way to create or change a record the repo already creates (a new endpoint, a bulk endpoint, a new service): can the existing path take the new kind with a small branch? When either answer removes a pathway the ticket or its brief asks for, it is a step 2 question, because it changes what gets built. Recommend the smaller design, and say what the bigger one would add. On one project a background sync of a whole population into another app (backfill, daily recheck, enrollment listeners) was built across three tickets, then dropped for creating each record when a user first needed it. A bulk endpoint with its own creation logic was replaced by one call per record through the existing create endpoint.
- **A new kind of user or record behaves like the existing kind.** When the ticket adds a segment next to an existing one (dependents next to subscribers, a new plan type, a new role), every behavior the requirements don't name as different stays the same as for the existing kind. A skip or an extra that the requirements don't state (an automation turned off, an alert the existing kind doesn't get) is not a small gap to decide. It is a step 2 question, and "same as today" is the recommendation, even when the ticket's notes suggest the difference. Check a note's premise in the code before acting on it: on care_platform #1277, a note said the automatic first reply mentioned providers, the implementer found it did not, and still skipped the reply for the new kind of patient. The product owner restored it.
- **Design choice.** If the ticket admits more than one materially different implementation — a feature flag vs. a removal, a new model vs. a column, sync vs. async, a config table vs. a constant — pick the one with the smallest diff that satisfies the acceptance criteria. "Turn off for now" means remove, not gate. This is the repo rule "keep it simple, especially to start"; the human can ask for the bigger design after seeing the small one work. Write the alternative and one sentence on why it lost into the closing summary under **Not built**, never into the code. If the choice is genuinely a product call rather than a size call, ask before step 3.

### 3. TDD — red, then green, one behavior at a time (implementer)

For each behavior identified in step 2:

- **Red:** write a test that exercises the behavior through its public interface — inputs and observable outputs or state, not internal calls or private methods. Run it and confirm it fails, and fails for the expected reason, not a typo or a setup error.
- **Green:** write the minimum code to make that test pass. Resist adding anything the current behavior doesn't require yet.
- **Refactor:** once green, clean up duplication or naming if needed, keeping the suite green throughout.
- Move to the next behavior. Don't write implementation code ahead of its test.

Test behavior, not implementation: assert on what the system does, not how it does it internally — no asserting a private method was called, no over-mocking a collaborator you could exercise for real. Follow the target repo's existing test style and framework rather than importing habits from elsewhere.

### 4. Commit (implementer)

- Only once every behavior from step 2 is implemented. Run the tests for the files this change touched and the existing specs that cover them, not just the tests this step added. Leave the whole suite to the repo's CI when it has one (care_platform, origami_claims, and home all do); run it locally only when the repo has no CI, or when the change is cross-cutting (a shared model, a migration, a config file). Commit once those are green, not mid-loop.
- With `--worktree` and a per-worktree stack, run tests in that stack from the worktree, never in the main checkout's containers. Always pass `-T` to `docker compose exec` (agent shells have no TTY). Scope frontend tests to the covering files, e.g. `docker compose exec -T care_assets yarn jest --maxWorkers=2 <files>`, rather than a full-suite command like `yarn precommit`; jest inside the asset watcher roughly doubles its memory.
- One commit covering the tests and the implementation together. Message describes the requirement, not the mechanics — `Add dark mode toggle to settings`, not `Add useState and CSS class`.

### 5. Evaluate: review, then validate

Both look at the step 4 commit, the **evaluated SHA**, and nothing commits between them. Fixes wait for step 6, so one fix pass and one scoped re-review cover everything both found. On care_platform 2423, fixes landed between review and validate, and a second full review ran over all of it: 69 minutes of review and 38 of validate before the push.

Run them one after the other, in this order:

1. **Review.** Run the `review` pipeline (`${GREYBEARD_ROOT}/workflows/code-review/AGENTS.md`) as a plain review that only reports, not `--fix`. Its run record marks the evaluated SHA as reviewed.
2. **Render check**, unless `--skip-ui` or the diff touches no view, template, component, or stylesheet. A smoke check, not validation: one mid-tier subagent loads each changed page once and takes one screenshot per page, in a headless `bb browser-automation` session per `${GREYBEARD_ROOT}/workflows/validate/BROWSER.md`.
   - Launch the app. With `--worktree` and a per-worktree stack, use the app URL from step 1 (it's already running). Otherwise check for a project-specific launch skill first (e.g. `run`), else start it per the target repo's conventions.
   - With `--worktree`: if the branch changed the stack's build or env config (`client/start.mjs`, `.env`, `docker-compose.yml`), restart the worktree's asset watcher from the worktree (`docker compose restart care_assets`, or `docker compose up -d` for compose changes) and wait for the rebuilt bundle before loading pages, or the screenshot shows the old build.
   - Sign in with the repo's local dev login (care_platform: `POST /api/sessions` with a seed user's `{email}`).
   - Prefix screenshot filenames with the branch slug and write them to thread storage (`p.screenshot({path, fullPage: true})`), never into the checkout.
   - With `--pr`, also take a **before** of each page: the same page and data rendered from `origin/<base>`, at the same viewport and crop, saved as `<branch-slug>-<page>-before.png` next to its `-after.png`. These pairs are the PR's screenshots (step 9).
   - No clicking through flows. Look at each screenshot next to the nearest existing page of the same kind (a list next to the queue list, a form next to an existing form) and report anything visibly off: spacing, row styling, icons, alignment, a component that did not render.
3. **Validate**, unless skipped (below). Run `${GREYBEARD_ROOT}/workflows/validate/AGENTS.md` against the branch with the ticket's criteria, using the app the render check launched. When it runs as a subagent, it returns the report and the run record as text in its final message, each under its file name, because subagents can't write report files; the main thread writes them to the run directory and commits them with `commit-data.sh`. Screenshots stay where the agent saved them. With `--skip-ui`, tell it not to drive a browser; it still uses HTTP and the local console.

- **Validate is skipped** with `--no-validate`; for a stacked branch (`--base`), because the stack is validated once from its top branch (step 8 says how); and when validate's step 2 finds nothing in the change it can exercise locally. Say which in the summary.
- With `--worktree`, all three run against the worktree. Don't check the branch out under `$GREYBEARD_DATA/sources/`, and ignore the review docs' `cd` into it. Give every lens, fixer, and gate agent the worktree path and the exact diff command, `git diff origin/<base>...HEAD` (`<base>` is `main` without `--base`). Record `Base: origin/<base> @ <sha>` in run records. Fixers commit in the worktree. Keep rspec and docker out of lens agents.
- Progress: one line as each of the three starts and one when it finishes. No per-lens, per-round, per-behavior, or per-test narration anywhere in this pipeline; the closing summary is the report.

### 6. One fix pass

Everything step 5 found is fixed together, before any re-review. The main thread classifies and decides; it sends the whole fix list to the implementer in one message, and the implementer makes every change below.

- **Review findings.** Classify them with `${GREYBEARD_ROOT}/workflows/review-fix/pipeline/01-triage.md`, then the implementer applies the `auto-fix` ones per `pipeline/02-fixer.md`. The `review-fix:` commit is unchanged from how that pipeline commits. Every nit the implementer does not apply gets `- #N left by agent — why` under `## Decisions` in the record that raised it; `open-findings.py` lists a nit with neither a fix nor that line, and the push hook warns about it. On origami_claims #9662, 3 of 15 nits went unapplied with no line, one of them a worker left with no `perform`, and human review asked about it.
- **Validate bugs.** Fix test-first, as in step 3, every bug the branch `introduced`, and every `unconfirmed` one whose repro runs through code this branch changed. Severe and moderate always; minor when the fix stays inside the changed area. One commit per bug, with the message in user terms (`Keep a sent message out of Drafts after Back`). Pre-existing and `couldn't reproduce` bugs go to the summary unfixed.
- **Render-check problems.** Fix a page that fails to render or looks visibly off from its neighbours.
- **Tests CI won't run.** When review keeps a finding that CI skips tests this branch adds (a tag guard, a missing system library, an excluded Gemfile group), fix it here, whatever triage classified it as. Use the smallest change that makes CI run them, usually a separate CI job for that tag on an image that has the library, and leave the main test job alone. Read the job config back to confirm it selects those tests, and say in step 8 that CI hasn't run the job yet. Only when the fix needs a CI setting or credentials the agent can't change does it go under **Needs you**, with what it would take. On care_platform #1107 this was the review's top finding, the closing list offered it as a follow-up, and human review raised it on the draft PR.
- **Decisions, taken optimistically.** For every `ask-user` finding and every validate question, take the recommendation you would give the human, as long as it stays inside the ticket's scope and a follow-up commit could undo it. Most often the recommendation is to leave the behavior as built, and nothing changes. When it is a change, make it test-first and put all of them in one `Apply review and QA recommendations` commit. Record every decision for step 8 either way, with what prompted it. For a review finding left as built, also append `- #N {accepted | not a bug} by agent — why` under `## Decisions` in the run record that raised it, so `open-findings.py` stops listing it.
  - **Leaving a finding or nit as built needs a reason the records have not already disproved.** The decision line names the risk that keeps it. If an earlier run record on the branch (a falsifier, a `Why` cell, a cross-repo check) already shows that risk does not exist, the decision flips and the finding is fixed.
  - **A copy this branch adds is not left as built because "the copies agree".** A finding that the branch adds another copy of a rule (a mapping, a fallback, a clash policy, a second creation path) is fixed by putting the copies behind one owner, or goes under **Needs you**. Agreement today makes a copy a nit only when the diff adds none (code-review step 8). On care_platform #1275 the agent accepted a third copy of a privacy-flag rule because all three agreed, and human review later asked for one shared path.
  - **A finding or nit raised in two rounds is not left by the agent.** It is fixed, or it goes under **Needs you** with both rounds' evidence.
  - **On a removal ticket** (a flag cleanup, dead code, a retired feature), a finding that something the branch left behind is now unused is fixed, including payload keys and types, as `01-triage.md` already says for `DIFF-TRIM` cuts.
  - On origami_claims #9662 the agent kept two always-empty fields on the type and in the payload "because removing them changes what Maple receives". Round 1's own record had found Maple stores blank answers as nothing, round 2 raised the fields again, and human review asked for them.

  Never take these decisions optimistically; they wait for the human under **Needs you**:
  - a change to which record a value is read from, or which event triggers a behavior;
  - a new table, column, or other durable state;
  - anything resting on a `pending console check`;
  - a product call between two different features.
- Run the tests for the files this step touched, as in step 4.

### 7. Re-review and re-check

- **`review --fix`** per `${GREYBEARD_ROOT}/workflows/review-fix/AGENTS.md`. Its scope check usually reports `scoped <evaluated SHA>`, so it reviews only step 6's commits, capped at 2 rounds. Each round's fixes go to the implementer instead of a new fixer agent; it follows `pipeline/02-fixer.md` and commits as that pipeline does. The re-review is still a fresh review. Skip it when step 6 made no commits; the step 5 review record already covers HEAD.
- **Re-check**, when step 6 fixed a validate bug or changed anything a user sees: `validate --check-only` with the original criteria plus each fixed bug's repro as a criterion, its expected result the fixed behavior. A criterion that now fails gets one more test-first fix and one more `review --fix`. Anything still failing after that goes under **Needs you**. Don't loop again.

### 8. Closing summary: one list

The run's one stop for the human, outside the scope questions in steps 1 and 2. Everything that would have been a mid-run question is here, already decided where it could be.

```
## Done
{1-3 sentences: what the user can do now} · {N} commits · review: {N} auto-fixed ({scoped | full}) · validate: {N}/{N} criteria pass, {N} bugs fixed, {N} open
- [{screenshot file}]({absolute path}): {what it shows}

## Decisions I made
1. {the decision, in user terms}. {why, one clause} ↳ {review #N | validate Q#N | ticket silent}

## Needs you
{N}. {only what step 6 could not decide, or "Nothing."}

## Not built
- {the alternative from step 2, and why it lost}

## Not fixed
- {pre-existing and couldn't-reproduce bugs, one line each}

## Domain questions
{N}. {Q-id}: {the question, one line} (answer it if you know; skip if not)

Say ok to keep all of it, a number to change one, or pr to push and open a draft PR.
```

- Link each screenshot worth opening on its own line, by absolute path, with what it shows: the change's current state first, then any open bug. Never a folder or a glob; leave out superseded shots or mark them `before the fix`.
- Number decisions, needs and domain questions in one run, so any of them can be answered by number. Leave **Domain questions** out when there are none.
- When the change touches UI and a person (not a parent agent) asked for it, leave the app running, open the main changed page in the desktop side-panel browser (`workflows/validate/BROWSER.md`) signed in as the test user at the changed state, and say which page is open. A parent agent gets the screenshots only.
- A kept review failure is never offered as "want a follow-up?". Step 6 either fixed it, listed it under **Decisions I made**, or put it under **Needs you** with what fixing it takes.
- For a UI change, open its core page in the BB panel before printing the list (`${GREYBEARD_ROOT}/workflows/validate/BROWSER.md`, Hand-off), and say which page it's on. Skip with `--skip-ui`.
- With `--worktree`: add the worktree path, the app URL, and how to clean up (`bin/worktree-teardown` from the worktree, then `git worktree remove <path>`, plus `git branch -D <branch>` once the branch is merged or abandoned). Don't tear it down; the human uses it to try the change.
- With `--base` (stacked): add one line, `Validate the stack once its last branch is built: validate --stack <top-branch> in <repo>`.

### 9. Draft PR, only with `--pr`

- Without `--pr`: step 8's last line is the offer. Do nothing else.
- With `--pr` (or when the human says `pr` afterwards): **first make sure HEAD is reviewed.** Run `${GREYBEARD_ROOT}/workflows/code-review/scripts/last-reviewed-sha.sh {repo} {branch}` from the checkout (with `--base`, prefix it with `REVIEW_BASE=origin/<base>`). Exit 0: HEAD is the SHA the newest run record reviewed; push. Exit 1 or 2: commits landed since the last review, or no review was recorded; run `review --fix` (its scope check keeps it to the new commits), then re-check, then push. Say in one line which SHA was reviewed. Write the run record and run this check in their own shell calls, then push in a separate call with nothing chained before it. The push hook (`hooks/warn-unreviewed-push.sh`; RUNTIME.md, Hooks) reads the run records before the command runs, so a record written in the same call as `git push` isn't there yet, and the hook warns "UNREVIEWED PUSH" on a reviewed commit. That happened on care_platform #1094 and origami_claims #9416. The same check runs before **every** later push from this thread (`push it`, a rebase, fixes after review comments): a push is never the first thing that happens to a commit. Then push the branch to `origin` and open a **draft** PR against `main` (`<base>` when stacked) with the GitHub MCP create-PR tool, `draft: true` (fallback: `gh pr create --draft`), title from the ticket's title with no ticket ID or number in it (the branch name already links it), body in the global `Pull request descriptions` format: a `### Description` of 1-2 short paragraphs on the user need and experience, then `### Visuals`, left empty: an agent can't upload images into a PR body, so print links to the before and after screenshots of each changed page (step 5; take them now if it didn't) under the PR URL for the human to drag in. When the branch adds or changes something another repo consumes (a new error, a field, an endpoint), the Description says in one sentence what that repo's users see when it happens, and names the PR or ticket that handles it there (`origami_claims #9755`). Otherwise a reviewer has to ask: on care_platform #1274 the review had flagged the other repo's handling of a new error and a ticket covered it, but the PR did not say so. Step 8's decisions, open items, and review and validate results stay in chat, not the PR body. No agent attribution line. Print the URL. Never mark it ready for review; that is the human's call.
- This is the only place in the greybeard workflows that pushes, and only on request.

### 10. Attach `agent-summary.md` to the Linear issue

Only when the input was a Linear issue. Runs after step 9, without asking: the ticket is the durable record of how and why this change was made, for anyone investigating it later.

- Fill `templates/AGENT-SUMMARY.md` from this run: the closing summary, the design choice and **Not built**, every decision from step 6 and every answer or steer from the human and what prompted it, the tests, the review and validate results, the commits. Write it to `$TMPDIR/<ticket-id>/agent-summary.md`: concurrent threads can share `$TMPDIR`, and a shared path has sent one ticket's summary, half overwritten by another run, to the wrong issue. Before uploading, check that line 1 names this ticket.
- **PHI-free.** Linear is not a BAA'd system. No member, dependent, or patient names, IDs, DOBs, or production URLs; describe data by shape. Check the file before uploading.
- Upload with `mcp__Linear__prepare_attachment_upload` (`filename: agent-summary.md`, `contentType: text/markdown`, exact byte size), then `curl -X PUT --data-binary @"$TMPDIR/<ticket-id>/agent-summary.md"` to the signed URL with every returned header verbatim (let the URL's host through the sandbox's network rules, `allowed_domains` in Claude Code; the URL expires in 60 seconds), then `mcp__Linear__create_attachment_from_upload` with title `agent-summary.md`.
- One summary per issue. If the issue's `attachments` already hold an `agent-summary.md` (a resumed run), upload the new one, then `mcp__Linear__delete_attachment` the old one.
- Replace the attachment only when what the branch does or why changes: a new behavior commit (an answer from step 11, fixes after review comments), a decision or steer, a validate result. A history rewrite that leaves the branch's changes the same (restack, rebase, fold, autosquash), a push, or opening the PR needs no new summary; Linear links the PR from `gitBranchName`. Start the new summary from the attachment on the issue, not a file left in `$TMPDIR`.
- If the Linear MCP is not connected or the upload fails, say so in one line and leave the file path in the closing summary. Never block the rest of the pipeline on it.

### 11. When the human answers

- `ok`: nothing changes. `pr`: step 9. Every review finding under **Needs you** that the answer leaves as built gets `- #N accepted by human — why` under `## Decisions` in its run record.
- A number with a different answer: the implementer makes that change test-first and commits it, one commit for the whole reply. A review finding answered with a ticket instead gets `- #N follow-up {ticket} by human — why` in its run record. Then `review --fix` (scoped to the new commit by its scope check), and `validate --check-only` on the affected criteria when a user would see the change. Print only what changed, in step 8's shape. Replace the Linear summary per step 10.
- An answer that extends the ticket's scope, or two answers that conflict: ask once before building.
- An answer to a **Domain question** changes no code. It stays in the thread, and `tidy`'s harvest writes it into the record (or run `harvest knowledge from --self` now).

## Notes

- **GitHub access: MCP first, `gh` as fallback.** Use the GitHub MCP tools (`mcp__GitHub__*`) for reading PRs, issues, files, reviews, and comments and for posting comments and reviews. They run inside the agent's process, so the shell sandbox, its TLS proxy, and the keychain never get in the way. Fall back to the `gh` command only when the MCP is not connected yet (it starts through npx and can lag at session start); in Claude Code `gh` is excluded from the sandbox, so it works without a retry. Pushing local commits is always plain `git`; the MCP cannot push a branch.
- **Review each branch, validate each stack.** Every branch gets its own review, stacked or not, except a `--turbo` prototype, which gets none until it's hardened. A stack, or a batch of tickets built on top of each other, is validated once from its top branch with `validate --stack`, which tags each bug with the branch that introduced it. Fix it on that branch with `implement` (it resumes the branch), then rebase the branches above it. Once a parent squash-merges, its child's PR shows the parent's commits again until the child is moved with `git rebase --onto origin/main <old parent tip>` and retargeted to `main`; the push after it is a force-push.
- **Ticket state goes in the ticket, not in memory.** Progress, PR numbers, flag status and open items belong in `agent-summary.md` and on the ticket, where the team sees them; a memory note about them goes stale the day the ticket ships. Save to memory only what outlives the ticket (a repo gotcha, a domain fact, a lesson about the workflow); `tidy` sorts those into the repo's agent docs, the domain records and the workflows when the track ends.
- **Re-reviews cover only what's new.** `review-fix` runs `code-review/scripts/review-scope.sh` first. After the first review, a few new commits get a scoped review of just those commits, not three more full rounds over the whole branch.
- **Push only from a reviewed SHA.** `scripts/last-reviewed-sha.sh` in the code-review workflow is the check; it reads the newest `HEAD SHA:` / `Final SHA:` from the branch's run records. On care_platform #980 one 193-line commit from acceptance testing and one 1000-line remodel each went out unreviewed, and every finding the human reviewers blocked on was in those commits.
- Never pushes and never opens a PR unless asked with `--pr` or a `pr` reply, and then only a draft — otherwise the same convention as `review --fix`. The human decides when the branch is ready for review.
- Never runs against a branch the user doesn't own — this pipeline commits as it goes, so it only ever runs on a branch you can write to, same reasoning as `review --fix`.
- If step 1 or step 2 turns up real ambiguity, stop and ask. Steps 3–7 assume the scope is already settled; anything they raise waits for step 8's list.
- Resuming: if the branch from a prior `/implement` run already exists with partial work, step 1 picks it up rather than starting over. With `--worktree`, that includes an existing worktree for the branch; re-running `bin/worktree-setup` there is safe.
