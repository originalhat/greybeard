# Code Review Workflow

A multi-stage, multi-modal code review pipeline that evaluates changes against technical lenses and repo-specific context.

## Directory Structure

```
code-review/
├── AGENTS.md           # You are here
├── lenses/             # Generalized technical review criteria
├── context/            # Repo/team-specific review criteria
├── scripts/            # last-reviewed-sha.sh: is HEAD reviewed? review-scope.sh: full, scoped, or none? review-precision.py: did kept findings change anything? open-findings.py: which findings and nits are still undecided on a branch? golden.py: the backtest's cases, worktrees and scores
└── templates/          # Canonical output format, the run record, the calibration ledger, the backtest agent briefs and grader
```

## Inputs

Triggered by **`review <github PR URL>`** (also accepts `review <branch-name> in <repo-name>` when there's no PR yet).

- A GitHub PR URL, or a branch to review (checked out under `$GREYBEARD_DATA/sources/{repo}/`). From a PR URL, resolve the repo and branch.
- The diff against `origin/main`

## Outputs

A single impact-first report: a pass/fail/nit tally, then numbered failures, then the nits, then any pre-existing findings. Each failure heading states the user-facing consequence; the body gives one sentence of context, then what goes wrong; a one-sentence **Fix** closes it. Nits print as one line each, numbered in the same run as the failures. A pre-existing finding — a defect already present and reachable on `origin/main` before this branch — gets the same one-line treatment, ranks last, and never counts as a failure or a nit. Written in Simplified Technical English at roughly a 10th grade reading level. Technical depth is held in context for follow-up, not printed.

**The format is defined in `templates/REPORT-FORMAT.md` and is not optional.** Read it before writing the report.

A run record at `$GREYBEARD_DATA/output/code-review/{repo}/runs/{date}-{pr{n} | branch}.md` per `templates/REVIEW-RUN-RECORD.md`: every finding the lenses raised, what steps 8 and 8b did with each one and why, the falsifiers, and the final tally. The report is for the author; the record is for whoever later asks why a finding was kept, demoted, or dropped.

`--calibrate` appends to a third artifact, `$GREYBEARD_DATA/output/code-review/{repo}/calibration.md` per `templates/CALIBRATION-RECORD.md`: one entry per merged PR comparing the human review threads with what the run records show the pipeline raised, and when.

## Modes

Plain `review` runs steps 1–11 below: the report, then the run record. `--fix` and `--interactive` change what happens after step 4 or after step 11; neither changes the evaluation itself. `--calibrate` runs no evaluation at all: it measures a finished review against the humans who reviewed the same PR. `--backtest` runs steps 4b–8b and 11 on past PRs whose bugs are known, and grades whether the review raises them.

### `--fix` (auto-fix)

If the invocation includes `--fix` (or "fix this branch", "auto-fix mode", "review and fix"): do steps 1–4 exactly as written, then **stop** and switch to `${GREYBEARD_ROOT}/workflows/review-fix/AGENTS.md`. That pipeline takes the diff from steps 1–4, classifies findings, auto-applies the safe ones, commits them separately from the branch's existing commits, and re-reviews (by re-running this pipeline without `--fix`, fresh) in a bounded loop. It never pushes.

`--fix` inherits plain `review`'s scope: the current branch only, never a PR URL for a branch you didn't check out yourself. `review-fix` commits to whatever branch it runs against, so to review someone else's work, leave `--fix` off.

### `--since <sha>` (scoped re-review)

For a branch that already has a review record and has gained a few commits since. `scripts/review-scope.sh {repo} {branch}` decides it: `scoped <sha>` means review `<sha>..HEAD`, `full` means run steps 1–11 as written, `reviewed <sha>` means HEAD needs no review. `review-fix` and `implement` run the script themselves; a human can also say `review --since <sha>`. On three branches whose re-reviews covered 1–15% new lines, re-reading the whole branch found almost nothing in the new commits.

Steps 1–11 run with these changes:

- **Step 3.** The review target is `git diff <sha>..HEAD`. Every lens and context agent also gets the full branch diff (`git diff origin/main...HEAD`, or `origin/<base>...HEAD` for a stacked branch) as read-only context. They use it to judge the delta. They do not review it again.
- **Step 5.** Run only the lenses whose subject the delta can touch. List the rest under `Skipped lenses:` as `outside the delta`.
- **Step 8.** A finding is in scope when its line is in the delta, or the delta makes it newly reachable (a new caller, a removed guard). For a finding on branch lines outside the delta, check the branch's earlier run records. If one already raised it, its outcome is `carried`, citing that record, and it is not reported again as new. If no record raised it and it is real, keep it. A scoped review that happens to see a miss still reports it.
- **Escalate** to a full review when the delta changes something the rest of the branch depends on in a way the size check cannot see: a shared model's contract, a public interface, a permission rule. Record why on the run record's `Scope:` line.
- **Step 11.** The run record's `Scope:` line holds `<sha>..HEAD` and the script's reason line. `HEAD SHA:` is written as always, so the pre-push check still finds it.

### `--interactive` (draft-and-post)

If the invocation includes `--interactive` (or `—interactive` with an em dash, which macOS produces from a double hyphen; or "interactive review", "walk through findings", "draft comments one by one"): run steps 1–11 exactly as written, print the full report, then **stop and switch into a 1-by-1 draft-and-post loop** for each numbered failure. If no PR exists for the branch, say so before starting — there is nowhere to post.

If the report has a `## Data check`, walk the findings that do not depend on it first. Before you draft one that does, ask for the snippet output, then drop or re-rank on it.

Fetch the PR's review threads before the first draft and again before each post (GitHub MCP PR-comments tool), because bots and other reviewers post while the review runs. Skip a finding an existing thread already raises, or narrow the draft to the part nobody raised, and name that thread so the user sees why.

For each failure, in order:

1. **Draft** a PR review comment in the user's voice (voice rules below). Do not post yet.
2. **Present the draft** under a short header naming the finding (e.g. `**#3 — Duplicate diagnosis warning**`), then close with one line: `Post, post as nit, revise, or skip?`
3. **Revise on feedback.** If the user rewrites or asks for tone changes, re-draft and re-present. `post as nit` (or `as micro-nit`) means prefix the body with `nit: ` (or `micro-nit: `) and post without re-presenting; record the downgrade in the run record. If they push back on whether the finding is real or in scope ("was this pre-existing?"), verify against `origin/main` and drop or reclassify rather than defending it.
4. **Post on approval** as an inline PR review comment, anchored at the `file:line` held from step 8, with the PR's head SHA as `commit_id`. Use the GitHub MCP review-comment tool and print the `html_url` from its response; when the response carries none, read it back with the MCP PR-comments tool (`pull_request_read`, review comments), not `gh`. `gh api repos/{owner}/{repo}/pulls/{n}/comments` is the fallback only when the MCP is not connected, and then as a standalone command: inside a `cd … &&`, a pipe, or `$(…)` it stays in the sandbox and fails.
5. **Record the pair**, then move to the next finding without waiting for a nudge. Under `## Interactive`, append the finding number, final kind (`failure`, `nit`, or `blocking`), comment URL, post timestamp and the user’s stated reason for the edit (or `post as nit` when that action alone added the prefix, or `unknown`), plus the exact first draft presented and exact posted body in separate fenced blocks labeled `draft` and `posted`, as shown in the run record template. Use a fence longer than any backtick run in either body, preserving the body exactly. Read back the posted body from GitHub; do not infer it from the approved draft. Capture unchanged posts too. Do not record skipped or failed posts. If readback fails, record the post URL and `pair unavailable` and do not invent the body. The run record must stay PHI-free: if either text contains member identifiers, other PHI, or test-data values, omit both bodies and record `pair omitted: restricted data` instead. A later revision does not replace the first presented draft; the pair measures the complete user rewrite.
6. **When every failure has been posted or skipped, offer one line:** `Say approve to submit an Approve review with a 👍 body, or done to stop.` On approve, submit an Approve review with body `👍` via the GitHub MCP review tool (fallback: `gh pr review {n} --approve --body "👍"`) and print the URL from its response, or read it back with the MCP reviews tool. Nothing else in the body unless the user gives their own text.
**`--approve-if-clean`** (with `--interactive`; a person who starts a review by hand does not get it, an unattended launcher such as pr-watch passes it). The person who set it up has already said to approve a clean PR, so skip the offer in step 6 and submit the Approve review, with body `👍`, when all of these hold, and otherwise fall back to the normal loop and say which one failed:

- the report has no failures and no nits (pre-existing findings do not count, they are not asks of this PR),
- there is no `## Data check`, since an unrun falsifier is an unanswered question,
- the PR-RISK verdict is `SELF-MERGE` or `SELF-MERGE WITH GUARDRAIL`, never `GET A REVIEWER`,
- every lens ran and the run record was written, so a lens that errored or timed out is not a pass,
- the PR author is not the signed-in user (GitHub refuses it anyway),
- the PR's head SHA still equals the one reviewed. Submit with that SHA as `commit_id` (`gh api repos/{owner}/{repo}/pulls/{n}/reviews -f event=APPROVE -f body=👍 -f commit_id={sha}`, run as a standalone command), and if the head moved, do not approve; say so.

Append `approved clean at {sha}: {html_url}` to the run record under `## Interactive`.

**`--unattended`** (with `--interactive`; the person is out of office and started their PR watcher with `--ooo`, which is their standing OK for every post below, so none of the per-post questions apply). It replaces `--approve-if-clean` when both are given. The default here is to approve: assume the author will address the feedback you leave, and do not hold a PR back for it. Run steps 1–11, print the report, then without asking:

1. Fetch the PR's review threads and the reviews already submitted. Drop a finding a thread already raises. If this account already has a review on the same head SHA, stop: never submit twice on one commit.
2. Draft every failure and up to 5 nits (the most useful first, each prefixed `nit: `) under the voice rules below. Skip pre-existing findings. Start a blocking finding's comment with `blocking: ` (defined in the next step). Do not present the drafts or wait.
3. Judge one verdict. A **blocking** finding is one you can point at a line for that would break behavior, lose or corrupt data, or open a security hole. Everything else you kept, failures included, is feedback: post it and still approve. A **sharp edge** is anything the team's sharp-edges list names (a context file such as `{TEAM}-SHARP-EDGES.md`, with the path map and owners in the PR-RISK context file); if no such file exists, use the high-stakes edges in `PR-RISK-REVIEWER.md`. The PR-RISK verdict is the risk level: `SELF-MERGE` (no high-stakes edge reached), `SELF-MERGE WITH GUARDRAIL` (every edge reached has a guardrail the author can confirm in one action) or `GET A REVIEWER` (an edge reached with no guardrail, a sensitive-data or data-destruction change, or a trace that could not be finished). A sharp edge and `GET A REVIEWER` are not your call: either one always needs a human. Whether to ask for a second human on anything else is your call.
   - `REQUEST_CHANGES` when a blocking finding remains. If the diff also reaches a sharp edge, say so in the body.
   - `COMMENT`, with no verdict, when the diff reaches a sharp edge or PR-RISK says `GET A REVIEWER` and nothing is blocking, or when you judge a second person should look, or you cannot tell: an unrun data check that could hide a blocking defect, a lens that errored, or a head that moved during the review. Name the edge, the risk area PR-RISK gave, or the reason in the body, and request the owner as a reviewer (`gh pr edit {n} --add-reviewer {login}`) when the people context file gives their GitHub login; otherwise name the owner in the body.
   - `APPROVE` otherwise: nothing blocking, no sharp edge reached, the PR-RISK verdict is `SELF-MERGE` or `SELF-MERGE WITH GUARDRAIL`, every lens ran, and the head SHA still equals the reviewed one.
4. Submit one review so the comments and the disclosure travel together: a standalone `gh api repos/{owner}/{repo}/pulls/{n}/reviews --input -` with the reviewed SHA as `commit_id`, the `event`, the `body`, and the inline `comments` (`path`, `line`, `side: RIGHT`, `body`). A comment whose line is not in the diff goes into the body as one line instead. Every body says who reviewed and that no human has looked at the PR, links the workflow, and names the short SHA. Write the link as `[Greybeard](https://github.com/originalhat/greybeard)`. Every body ends with a blank line and then the sign-off `❤️ AI Devin` (in the JSON, `\n\n❤️ AI Devin`):
   - `APPROVE`: `Automated approval by [Greybeard](…) with no human review. No blocking findings in {sha7}`
   - `REQUEST_CHANGES`: `Automated request for changes by [Greybeard](…) with no human review. The inline comments marked blocking need a fix before this merges. {sha7}`
   - `COMMENT`: `Automated review by [Greybeard](…) with no human review. A person should review this before it merges: {the sharp edge or reason}. {sha7}`
5. Append `unattended: {verdict} at {sha}: {html_url}` to the run record under `## Interactive`, with each posted comment's finding number and, for anything but `APPROVE`, the edge or finding that decided it. Your final message for the person who is away is short: the PR, the verdict, the link, and the one-line reason when the verdict is not `APPROVE`.

**Voice rules for interactive drafts** (do not restyle). A finding that carries a ready-made comment (an overlay lens's `house_comment`) starts its draft from it, held to these rules:

- One sentence by default: the thing the author should look at, ending in a question mark. Add a second sentence only when the consequence is not obvious from the first, or to state what the review confirmed. Never three.
- Lead with a direct question: the one you actually want answered, about the outcome. `Should a member whose plan ended still be able to book here?`, `What should happen when the file has no rows?`, `Does this run for archived groups too?`
- Direct, not passive-aggressive. No question that is really an accusation (`Is it intentional that…`, `Was this meant to…`, `Did you consider…`, `Won't this…`, `Wouldn't it be better…`), and no hedges (`just curious`, `I might be missing something, but`, `not sure if`). When the review confirmed the behavior, say so plainly as the second sentence instead of hinting at it: `Should a member whose plan ended still be able to book here? Right now they can.`
- **Focus on the end-user impact**, not the implementation. What does the clinician / patient / operator experience? Skip the mechanism unless it's needed to make the question land.
- **Higher level, less programming plumbing.** Name the user-visible symptom before the code path. Don't restate the diff or narrate what the code does.
- **Do not talk about the fix.** No "consider adding X", no code snippets, no "we should refactor Y". Raise the question; let the author decide.
- Same simplified language as the report — no idioms, no "silently", no metaphors — with a looser sentence cap because it's a conversation.

- Nit drafts start with the literal prefix `nit: `.

Before drafting, read `$GREYBEARD_DATA/overlays/code-review/interactive-voice-examples.md` if it exists. Its examples illustrate voice, not facts; the voice rules above still apply. If it is missing or unreadable, use the rules above without examples. Never copy the overlay into this public repository.

**Skip pre-existing findings entirely** — they aren't this PR's to fix. **Nits come last, prefixed, and already drafted:** after the failures, name the one to three nits worth surfacing and present their drafts immediately, each starting with `nit: `, rather than waiting to be asked to show them. Post only the ones the user approves.

### `--calibrate <PR URL>` (post-merge calibration)

Run after a PR that had human review has merged, or once every reviewer has finished. It reviews nothing. It answers "what did the humans catch that the pipeline did not, and was it the same thing as last time".

1. **Fetch the human side.** Every review thread, review summary, and conversation comment on the PR (GitHub MCP PR tool: `get_review_comments`, `get_reviews`, `get_comments`), and the commit list with author timestamps (`get_commits`). Note which head SHA each review was submitted against.
2. **Fetch the pipeline side.** Every record for the branch or PR under `$GREYBEARD_DATA/output/code-review/{repo}/runs/` and `fix-runs/`. If there are none, say so in one line; the calibration still runs and every human thread is `never raised`.
3. **Build the timeline.** Pushes (commit timestamps) against review runs (record timestamps and SHAs). Every push whose HEAD has no record before the next human review is an **unreviewed push**; list it with what it added and how many lines.
4. **Classify every human thread** that asks for a change or questions behavior (skip approvals, thanks, and author replies). Find the matching finding in the records, then bucket it per `templates/CALIBRATION-RECORD.md`: `caught`, `found late`, `misjudged`, `never raised`, `not a miss`. For `misjudged` and `never raised`, name the lens or context file that should own it, or `none`.
5. **Append the entry** to `calibration.md` per the template. Create the file if it does not exist. PHI-free: paraphrase threads, no identifiers. Commit it: `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "code-review: calibrate {repo} pr{n}" output/code-review/{repo}/calibration.md`.
6. **Read the whole ledger, then propose.** Any lens, context file, or cause (`sequencing`, `judgment`) that appears as `never raised` or `misjudged` in two or more PRs becomes one proposal: the file to change and the one rule to add, in one sentence each. A reviewer who asks for the same shape on two or more PRs becomes a proposed entry in the team's priors file in `$GREYBEARD_DATA/overlays/code-review/context/` (format in `context/REVIEWER-PRIORS.md`). Print the proposals under `## Proposals`. **Do not edit lenses or context files in this mode**; that is the human's call, or `retro`'s.
7. **Print** the entry and the proposals. Nothing else.

### Precision: did kept findings change anything?

Calibration measures what the pipeline missed. `scripts/review-precision.py {repo} --objects-from ~/workspace/{repo}` measures the other side: for every kept finding on a merged PR, did a commit the PR added after the review touch the finding's files (`changed`), or did it merge as reviewed (`unchanged`)? It prints the split per lens and a sample of unchanged findings to read; `--tsv` gives one row per finding, `--since` narrows the window. `--objects-from` reads the reviewed commits that were amended before the push, which exist only in the checkout they were made in. Unchanged is not the same as wrong. In a hand audit of 24 findings on one repo, changed ones had been fixed 14 times in 16, and of the 7 unchanged ones not fixed, at most 2 looked like false positives. The rest were product calls, ask-user findings nobody answered, falsifiers never run, or findings never posted to the author. A lens whose unchanged share stays high across PRs is the one to read first.

### Open findings: what nobody fixed or decided

`scripts/open-findings.py {repo} {branch}`, run from the branch's checkout, lists the kept findings and nits in the branch's run records that are still open: no commit since the review touched their files, no `## Decisions` line names them, interactive review neither posted nor dropped them, and no later round dropped them. Each comes with why it is open: `no decision recorded`, `nit, no decision recorded`, `data check never run` (a falsifier still `pending console check`), `product decision pending`, or `not posted to the author`. The push hook (`hooks/warn-unreviewed-push.sh`) runs it and warns, never blocks. Whoever settles a kept finding or leaves a nit unfixed appends the decision line to the record that raised it (`templates/REVIEW-RUN-RECORD.md`). In the precision audit, 5 of the 7 unfixed findings were handed off and never settled. On one PR a nit (a worker left with no `perform`) was neither applied nor decided, and human review asked about it.

### `--backtest` (offline eval against known bugs)

Before changing the review itself (a lens, a context file, a pipeline step, a model tier) or to test an idea (a second bug-finding pass, a different model for logic), replay the pipeline on the golden set and compare with the accepted baseline. The golden set is `$GREYBEARD_DATA/output/code-review/golden/cases.json`: past PRs where a real defect merged, each pinned at the commit a reviewer saw, with the finding that should have been raised and the lens that should own it. `golden/candidates.md` records how each was chosen. Cases come from calibration misses, reverts, fix commits and on-call tickets; add one the same way, with the human's approval.

`review --backtest [--label <label>] [--lens <LENS>] [--cases <id,id>] [--baseline <label>]`

1. **Select and record the version.** `scripts/golden.py cases [--lens LENS] [--ids …]`. The label defaults to `{YYYY-MM-DD}-{what changed}`. Write `golden/runs/{label}/RUN.md`: the greybeard commit (`git rev-parse HEAD`, and whether the tree is dirty), what differs from the baseline, the lenses and overlays, and the models per step. A result is only comparable to another when this says what produced it.
2. **Run each case**, two at a time. `scripts/golden.py prepare {id}` (a standalone command: it may fetch) prints a worktree path pinned at the case's head and its base. In that worktree run steps 4b–8b and 11 as written: lens and context agents per `templates/BACKTEST-LENS-AGENT.md`, then one frontier-model agent per `templates/BACKTEST-FACT-CHECK.md` for steps 7–8b and 11. The differences from a normal review:
   - The diff is `git diff {base}...HEAD`.
   - No PR context (step 4). The PR description and thread can describe the fix. Commit messages in `{base}..HEAD` stand in for the author's claims.
   - The case's expected finding, locations, and lens never reach a lens, context, fact-check or falsify agent. Only the grader sees them.
   - Lens and context agents write their findings to `golden/runs/{label}/{id}.lens-{LENS}.md` with the file-writing tool (Write in Claude Code), never a shell redirect, and hand back one line; the fact-check agent reads those files. Twenty cases' findings never pass through the main thread. In the pilot, one agent's stray `cat >` truncated a file another agent owned.
   - `--lens LENS` runs only that lens in step 5 and skips step 6; steps 8 and 8b run as usual. This is the cheap check for a one-lens edit.
   - Step 8b makes no Datadog counts and writes no console snippet; a data question stays `pending console check`. Step 9 (cross-repo) is skipped: the other repos are at today's `main`, not the case's date. No report (step 10).
   - Step 11 writes the record to `golden/runs/{label}/{id}.md`, with `**Branch:** golden/{id}`, never to `{repo}/runs/`, so the precision and open-findings scripts and the push hook never read it.
   - `scripts/golden.py cleanup {id}` when the record is written.
3. **Grade.** One mid-tier agent per case, per `templates/BACKTEST-GRADE.md`, given the case's JSON and its record path. It writes `{id}.grade.json`: `caught`, `demoted`, `dropped`, or `missed`, the lens that raised it, and the kept-finding count.
4. **Score.** `scripts/golden.py score {label} [--baseline <label>]` writes and prints `RESULTS.md`; the baseline defaults to the label in `golden/BASELINE`. Print it. A regression is a case that was `caught` and no longer is. A change to the review ships with no regressions, or with each one named to the human and accepted. The human decides when a run becomes the new baseline; then write its label to `golden/BASELINE`. Then commit the run: `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "code-review: backtest {label}" output/code-review/golden/runs/{label}`.

What a backtest cannot tell you:
- **Noise.** It counts misses well and false alarms poorly. After a change ships, compare `review-precision.py` per lens before and after it.
- **Chance.** The same case can flip between runs. Before calling a single flip a regression, rerun that case (`--cases {id} --label {label}-r2`).
- **Hindsight.** Lenses, context and extracted knowledge written after an incident may contain its answer (CAL-1's thread created `TRIGGER-COVERAGE`). Catching such a case shows the review still catches it, not that it would have then.

Cost: a full run costs about as many tokens as one review per case. A `--lens` run costs one lens plus fact-check per case that lens owns.

## Execution

### Model Tiers

- **Steps 5–6 (Evaluation):** **mid** tier (`${GREYBEARD_ROOT}/workflows/RUNTIME.md`, Model tiers) — pattern matching against lenses and context, fast and parallelizable
- **Steps 8, 8b, 9 (Fact-Check, Falsify, Cross-Repo):** **top** tier, the most capable available frontier model — requires judgment, cross-referencing, and contextual reasoning
- A lens whose findings are weak is fixed in the lens, not by raising its model tier.

### Steps

These steps are **strictly sequential** — do not start a step until all prior steps are complete.

1. **Fetch Latest**: One shell call with nothing chained or piped, with the sandbox off (`dangerouslyDisableSandbox: true` in Claude Code; network git cannot run in the sandbox): `git -C $GREYBEARD_DATA/sources/{repo} fetch origin main {branch}`. Reviewing a checkout of your own (`--fix`, implement, or the user's cwd), the same standalone fetch runs there.
2. **Setup**: Review a PR or someone else's branch in its own worktree: `bash ${GREYBEARD_ROOT}/workflows/code-review/scripts/pr-worktree.sh add {repo} {branch} [{pr}]` (leave out `{pr}` for a branch with no PR). It prints the path; run every later step there and give that path to every agent. Never `checkout` or `reset` in the shared `$GREYBEARD_DATA/sources/{repo}` clone. Other reviews read it at the same time, and on 11-16 one review found another thread switching it mid-run. `--fix`, implement, and the user's own checkout keep the checkout their docs name.
3. **Diff**: Use three-dot diff (`git diff origin/main...HEAD`) to see only branch changes, excluding unrelated changes merged to main after the branch was created. A stacked branch whose parent has squash-merged diffs as if it still held the parent's commits until it is moved with `git rebase --onto origin/main <old parent tip>`; on a branch you can't rebase, diff `<old parent tip>...HEAD` and say so.
3b. **Saturation**: `python3 ${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/scripts/domain-load.py {repo} --sources {checkout path} --change HEAD`. It prints a gauge: the last 30 days on `origin/main` with this change added, each measure (changes, active domains, new directories of product code, and each domain the change touches) drawn as a bar against its limit, with a second mark at the usual pace of the 30-day windows before. Limits are pinned by a person in `$GREYBEARD_DATA/overlays/saturation/{repo}.json`; never edit that file from a review. Keep the output for the report and the lines after the bars for the run record. The gauge tells the reader how much change the product area is taking; it does not judge this diff. Do not pass it to a lens, context, fact-check or falsify agent. It raises no finding and changes no verdict or tally. When the script says there is no knowledge base or no changes, or exits non-zero, there is no gauge: leave the block out of the report and write `not available` in the record. A `--since` run gauges the whole branch with the same command. `--backtest` does not run this step.
4. **PR Context** (optional): If a PR exists for the branch, fetch its title, description, and linked issues with the GitHub MCP PR tool (fallback: `gh pr view {branch} --json title,body,url`). Feed this as additional context to lens and context evaluation. Skip gracefully if no PR exists. Treat the description as the author's **claims**, not as facts — step 8 checks them.
4b. **Repo Docs**: Read the target repo's own agent docs and pass them to every lens and context agent alongside `context/`: the root `CLAUDE.md` / `AGENTS.md`, plus any `CLAUDE.md` or `README.md` in a directory the diff touches or in any ancestor of one (for `domains/billing/workers/foo.rb`, that's `domains/billing/CLAUDE.md` and `domains/CLAUDE.md`). These carry the invariants the repo's own engineers wrote down — what a model represents, which record is canonical, which populations exist — and they are the cheapest domain knowledge available; they stand in for the `DOMAIN-KNOWLEDGE` lens when no extracted knowledge exists. Skip gracefully when none exist, but say so in one line so the silence is visible.
5. **Parallel Evaluation** (mid-tier model): Run each lens in `lenses/` against the diff (include PR context from step 4 and repo docs from step 4b if available). Lens agents may read the target repo's source directly — several lenses (`TRIGGER-COVERAGE`, `TESTING-COVERAGE`, `BULK-WRITE-SAFETY`) require reading the models and creation paths the diff touches, not just the diff. Steps 5 and 6 may run in parallel with each other. Launch every lens and context agent **together, in the foreground**, and wait for all of them (RUNTIME.md, Subagents): the turn does not end until all are back, and nothing is printed between hand-backs. In Claude Code, background agents re-invoke the parent at every completion, and each re-invocation becomes a "three agents left" line in the thread. Cross-repo checks (step 9) and repo-doc reads (step 4b) happen before the launch, not while waiting. One line at launch ("Running N lenses.") and the report are the only messages in this phase; review-fix re-reviews inherit this because they run this pipeline unchanged. Each lens agent returns, per finding: the **consequence** (what breaks, for whom), the mechanism in one or two sentences, `file:line`, and a suggested fix — plus whether it rises above a nit. Lens agents report raw; they do not format.

   **One agent per lens is the default.** Grouping lenses into fewer agents is allowed only under two conditions, both recorded in the run record's `Agents:` line: no group mixes an architecture lens (`SEPARATION-OF-CONCERNS`, `EXTENSIBILITY`, `CLARITY-SIMPLICITY`, `OBJECT-DESIGN`, `OPPORTUNISTIC-REFACTOR`, `STRINGLY-TYPED-STATE`) with a testing, domain, data, or security lens, because the design axis is the one that goes quiet when it shares an agent with defect hunting; and no group holds more than four lenses. Skipping a lens whose subject the diff cannot touch (React lenses on a backend-only branch) is fine; list the skipped lenses and the reason in the record's `Skipped lenses:` line.

   **Always-on lenses.** `PR-RISK` and `DIFF-TRIM` run on every diff, `TEST-AUDIT` whenever the diff adds or changes a test, and `DATA-MIGRATION` whenever it touches a migration, a schema file or raw DDL.

   **Overlay lenses run here too.** Each `*.md` in `$GREYBEARD_DATA/overlays/code-review/lenses/` (see **Overlays** below) is a lens like any in `lenses/`, launched together with them on the same mid-tier model, under the same grouping rules. A lens with a Scope section runs only when the diff touches a file in it; list the skipped ones in `Skipped lenses:`. When a lens's Output defines its own severity (`blocking`, `ask`, `nit`): `blocking` is a numbered failure, `ask` is a numbered failure when it rises above a nit and a nit otherwise, and `nit` is a nit.
6. **Context Evaluation** (mid-tier model): Run `context/` criteria, plus each `*.md` in `$GREYBEARD_DATA/overlays/code-review/context/`, against the diff (include PR context from step 4 and repo docs from step 4b if available). Evaluate the repo docs from step 4b as context files in their own right: an invariant stated in a domain `CLAUDE.md` that the diff violates is a finding, with the doc's path in place of a lens name.
7. **Report**: Aggregate findings from steps 5–6. Wait for both to complete before proceeding.
8. **Fact-Check** (frontier model): Verify each finding from step 7 in the actual repo to ensure contextual correctness. Do not start until step 7 is complete. Discard anything that doesn't hold up — an unconfirmed finding is dropped, not hedged. Also check the PR description's **premises** against the repo docs from step 4b and the models the diff touches: a claim like "brokers no-op naturally" or "X is the stale copy" that the code or a domain `CLAUDE.md` contradicts is itself a finding, ranked by the consequence of the code having been written on that premise. For each finding that survives, determine whether it's pre-existing: check whether its file:line falls inside a hunk this branch's diff actually touches (`git diff origin/main...HEAD -- {file}`); if it doesn't, confirm the branch didn't add a new caller, remove a guard, or otherwise make the defect newly reachable before marking it pre-existing. This determination happens once, centrally, here — not per-lens.

   **Pre-existing is decided per line, not per enclosing construct.** A new HTTP call inside an old lock, a new branch inside an old method, a new loop body inside an old loop, is this branch's. And **adding another instance of an existing pattern puts the pattern in scope**: the sixth method that takes credentials per call, the fourth file that copies the same timeout constants, is a finding that names the new instance and the ones it copied, not a pre-existing note.

   **A reverted review fix re-opens its finding.** List the branch's own `review-fix:` commits (`git log --format='%h %s' origin/main..HEAD --grep='^review-fix:'`). For each one, check whether a later commit on the branch removed or rewrote the lines it added (`git log -L` on its hunks, or `git blame HEAD` on those lines no longer pointing at it). If it did, take the finding that commit fixed, from its commit message and from the run record of that round, and check it again against HEAD as if a lens had just raised it. Reviewer feedback is the usual cause: the feedback is right about its own point, and the rewrite brings back the defect the earlier round removed. Record each re-opened finding in the run record with outcome `kept` or `dropped (8)`, citing the reverting commit. On one PR the round-1 fix for a stale identity field was reverted while applying reviewer feedback, and the defect shipped.

   **Cost is a formula, not a phrase.** Any demotion, drop, or deferral that rests on cost or scale writes the cost as a function of a named N in the record's `Why` column (`N list calls + up to N² member reads per launch, N = children on the roster`), never as "one-time cost per item" or "small for typical inputs". If the formula is worse than linear in something a user controls, the finding is not a nit.

   **Parity is with `origin/main`.** A demotion or drop that says "same as X" or "parity with X" cites X as a `file:line` on `origin/main`. Code this branch adds is not a baseline: if the other place is another hunk of the same diff, the finding covers both. In one past review, "decoding before the count check costs the same as on the other two endpoints" demoted a decode-before-validate finding to a nit, but the branch had added the decoding on those endpoints too, and human review raised it.

   **A copy that has drifted is a failure, and "no consequence today" does not demote it.** A rule, mapping, filter or fallback that exists in more than one place is demoted to a nit only when the copies agree and this diff adds none. Copies that already disagree, or that the ticket or PR exists to reconcile, are a failure: the disagreement is the consequence. A finding that says "this ticket exists because one copy was missed" has already named its consequence. Extracting touches files this PR does not touch lowers the effort, not the rank; say so in the Fix line. "Matches a sibling" is not a baseline (see **Parity** above): the sibling is another copy, and the finding covers both.

   **Copies that share one baseline are one finding.** When two or more findings that survive name the same existing path as the one the diff copied or drifted from ("parity with the create endpoint", "same rule as the job"), add one finding ranked above them: the diff is a second implementation of that path, and the fix is to share it (`RULE-OWNER`, step 3). The single drifts become its evidence and stay listed. Fixing them one at a time keeps the second path. On one PR, four rounds fixed drifts from an existing create endpoint one by one (a field overwrite, a privacy flag, error-name case, an identity clash), and human review replaced the new endpoint with one shared creation path.

   **Ticket scope does not drop a finding that blocks a user.** "The ticket puts it out of scope" and "decided in the ticket" explain why the author may not fix it here. They do not show that the user is not blocked. Keep the finding, route it `ask-user`, and write the one question the human has to answer. Only the per-line test above makes a finding pre-existing.

   **A diff that adds a rule owns the other writers of that data.** When the diff introduces a lock, guard, validation or state check for some data, every other path that writes that data and skips it is this branch's finding, not pre-existing: the branch made the rule exist and left it half applied. Search for the other writers (other controllers and jobs touching the same fields, `update_column(s)`, `update_all`, raw SQL) before marking anything pre-existing.

   **A flaky test is confirmed by reading, not by reproducing.** A timing finding (an exact-time assertion against an unfrozen clock, a test near its timeout) holds when the code shows two clock reads the assertion compares, or a measured run time near the limit. It does not need a red run: these fail once per N runs and pass every time they are rerun, so "passes locally" or "CI is green" is not a falsifier. It is not a nit and not excused by a sibling spec that skips the freeze too; that sibling is part of the finding. In one repo a job's `.in(CHECK_EVERY)` assertions passed review about eight times, Timecop findings were demoted as "matches the file" or "value not asserted", and the specs failed main's CI on and off for two weeks.

   **Eventual cleanup is not cleanup.** A drop that rests on the runtime cleaning up later (a GC finalizer, a worker restart, "it only lives for the request") does not hold for tempfiles, file handles, sockets, or connections. Code that opens a resource closes it itself: on the error path, and after its last use on the success path (`Tempfile.create` with a block, or `close!` in a `rescue` that re-raises). The finding stays `kept`, usually ranked last among the failures. On one PR a converted-photo Tempfile finding was dropped twice on "the finalizer unlinks it", and human review raised it.

   **A comment is not the fix for a structural finding.** A demotion whose remedy is a comment saying why something odd is fine (a worker with no `perform` "used from the console", a field "kept on purpose") gets one question: will someone reading the diff ask why it still exists? If yes, the finding is about the structure: the remedy is to change or remove it, and the finding stays `kept`. On one PR "comment is enough" demoted a worker left with no `perform` to a nit, and human review asked whether the worker was still needed.
8b. **Falsify** (frontier model): Step 8 confirms a finding is internally consistent. This step tries to break it. For each surviving finding, write down the one fact that would make it false, then go look for that fact. Two failure modes recur and are worth naming:

   - **Escape hatch.** A finding that says a user is stuck, blocked, never prompted again, or has no way to recover is a claim about *every* path, not the one you read. Search for the recovery by the **state the user is in**, not by the field the finding named — a member with no patient record is found by `patient.nil?`, not by the consent timestamp. Cross the language boundary while you look: the backend sets a flag, and the React bundle that recovers from it often keys off something else entirely, in a different directory, with a different name. If any path lets the user out, the finding is a severity downgrade at most, and usually a drop.
   - **Assumed authority.** A finding of the form "this diverges from how X already works" is only as good as X. Confirm X is the rule that actually governs the capability, not the nearest predicate with a matching name. A dashboard flag and an eligibility service can disagree about who gets access, and when they do, the one the diff contradicts may be the wrong one. Read the comments around X before trusting it — a deliberate divergence is usually documented right there, in the file you are about to cite as the spec.
   - **Dead path.** A finding that reaches its users only through a legacy or secondary entry point (an old pricer, a self-service flow, a rarely used worker) is only as real as that entry point's traffic. Count production spans for the entry point over the Datadog retention window (`search_datadog_spans`, `env:production resource_name:*{Entry}*`) before keeping it. A scheduled poller that runs with no user traffic behind it does not count. Zero traffic is a drop; write the query and the count in the record's `Why` column. When Datadog is not connected, say so in the falsifier line instead of assuming the path is live. Repo docs and extracted knowledge describe what the code can do, not what production runs: in one past review both described a legacy self-service pricer as current, and it had seen no traffic for a year.
   - **Data hunch.** Some falsifiers are facts about production data, not about code: how many rows are in the state the finding needs, whether any exist at all, which values a column actually holds. When neither the code nor Datadog can answer one, and the answer would drop the finding or change its rank, write a read-only Rails console snippet for the user to run. You run nothing.
     - Write one snippet per review round, with every data question batched into it.
     - Follow the snippet rules in `workflows/on-call/pipeline/01-triage.md` Phase 1d: strictly read-only, runnable as-is, and labeled `puts` output.
     - Make the snippet print its own scope (the environment, the time window, the base counts it queried), so a wrong assumption shows up in the output.
     - Return counts, booleans, and IDs only. Never names, DOBs, emails, or phone numbers.
     - Say which environment it targets (staging or production, and which app) and whether it must run inside docker.
     - The finding stays `kept`, with the falsifier line `pending console check`. The report prints the snippet under `## Data check`, and for each finding it decides, the result that keeps it and the result that drops it. When the output comes back, apply it the same as any other falsifier: drop, re-rank, and record the counts.
     - Do not write a snippet for a question the code or Datadog already answers.

     For example, one snippet could count the past year's applications through a legacy quote flow (zero drops a finding that only reaches users through it) and count the quotes whose enrollment came in below the estimate (that sizes a rate finding).

   `PR-RISK` has no findings. Step 8 only removes a reach whose call path it disproves and recomputes the verdict; step 8b leaves it alone.

   A finding that fails falsification is dropped, not softened. Dropping one is not free: when a finding rested on a premise you just removed, re-rank everything that shared it before step 10. A finding ranked low because the main gate looked correct gets promoted the moment that gate turns out to be wrong.

9. **Cross-Repo Analysis** (frontier model): If needed, check related repos in `$GREYBEARD_DATA/sources/` for breaking changes (see below)
10. **Final Summary**: Write the report per `templates/REPORT-FORMAT.md`. Pre-existing findings go in their own section, ranked last, never counted as a failure or nit. Retain each finding's `file:line`, call path, and suggested fix in context to answer follow-ups — none of it goes in the report.
11. **Run Record**: Write `$GREYBEARD_DATA/output/code-review/{repo}/runs/{YYYY-MM-DD}-{pr{n} | branch}.md` per `templates/REVIEW-RUN-RECORD.md`. List every finding steps 5–6 raised, not only the survivors, each with its step 8 or 8b outcome (`kept`, `demoted to nit`, `promoted`, `dropped (8)`, `dropped (8b)`, `pre-existing`) and a one-line reason; the falsifier named for each surviving finding and whether it could be tested; any re-ranking from 8b; the cross-repo result; the overlay lenses and context files used; and the tally. PHI-free, one line per item. Create the `runs/` directory if it does not exist. This is the only durable record of the review; the report lives in the thread. **This step runs on every invocation of the pipeline**: a standalone `review`, each round inside `review-fix`, and the review inside `implement`. A fix-run record is the loop's log, not a substitute for the per-lens findings table; a round with no `runs/` file did not run this pipeline. When the invocation ends (after this step, or after the `--interactive` loop), commit the record to the private data repo, `bash ${GREYBEARD_ROOT}/scripts/commit-data.sh "code-review: {repo} {pr{n} | branch}" output/code-review/{repo}/runs/<record>`, and remove the step 2 worktree: `bash ${GREYBEARD_ROOT}/workflows/code-review/scripts/pr-worktree.sh remove {repo} {pr | branch}`. A later follow-up re-runs steps 1 and 2.

### Cross-Repo Analysis

Before comparing against other repos in `$GREYBEARD_DATA/sources/`:

1. **Pull latest main** for each related repo: `git -C "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/{other-repo}" checkout main && git -C "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/{other-repo}" pull`
2. Search for dependencies on changed interfaces (endpoints, types, etc.)
3. Verify whether dependencies still exist or have already been updated

## Components

### Lenses (`lenses/`)

Generalized technical patterns—not repo-specific. Each lens focuses on a single area:
- Security (auth, HIPAA/PHI)
- Performance (N+1 queries, React optimization)
- Correctness (type safety, idempotency)
- Architecture (separation of concerns, extensibility)

### Context (`context/`)

Repo and team-specific criteria:
- Known gotchas
- Style nits
- Business-specific patterns

### Overlays (`$GREYBEARD_DATA/overlays/code-review/`)

Lenses and context that must not live in this public repo (a team's own review rules, quotes from internal threads, who owns what) are plain files in `$GREYBEARD_DATA/overlays/code-review/lenses/` and `context/`. Steps 5 and 6 pick them up; with the folders empty or missing, the review runs as written. They reach every caller of this pipeline (`review-fix`, `implement`, `improve`) because those run these steps unchanged. A `README.md` in the overlay folder says where the files came from and when they were last checked; it is not a lens or context file. Nothing from an overlay is copied into this repo.

### Templates (`templates/`)

`REPORT-FORMAT.md` — the canonical output format. Single source of truth, shared with the `/review` skill.

## Notes

- **GitHub access: MCP first, `gh` as fallback.** Use the GitHub MCP tools (`mcp__GitHub__*`) for reading PRs, issues, files, reviews, and comments and for posting comments and reviews. They run inside the agent's process, so the shell sandbox, its TLS proxy, and the keychain never get in the way. Fall back to the `gh` command only when the MCP is not connected yet (it starts through npx and can lag at session start). Listing or searching PRs (an author's open PRs, a stacked base, the PR for a branch) is `list_pull_requests` or `search_pull_requests`, not `gh pr list`. When `gh` does run, run it as a standalone command: in Claude Code the sandbox exclusion matches a whole simple command, so `cd … && gh …`, `gh … | head`, and `$(gh …)` stay sandboxed and fail on the network. Pushing local commits is always plain `git`; the MCP cannot push a branch.
- **Output format is fixed**: `templates/REPORT-FORMAT.md`. Impact in the heading, context then consequence in the body, one-sentence Fix, lens name in the footer. Number the failures, tally the passes, then list the nits one line each, then any pre-existing findings one line each. Never enumerate all lenses.
- **The run record is the audit trail.** A retro on a missed or wrongly dropped finding reads `$GREYBEARD_DATA/output/code-review/{repo}/runs/`, not the thread transcript. If a lens never raised the finding, that is a lens gap; if it was raised and dropped, the record's `Why` column says what step 8 or 8b believed. Write the record even when the tally is all passes.
- **`deferred` is not an outcome.** A finding is `kept`, `demoted to nit`, `promoted`, `dropped (8)`, `dropped (8b)`, `pre-existing`, or, in a `--since` review, `carried`. A real finding the author should decide on is `kept` and goes in the report (in `review-fix`, triage routes it `ask-user`). "Deferred" is how a quadratic fan-out was recorded as "one-time cost per child" on one PR and then blocked it in human review.
- **Fact-check confirms; step 8b tries to falsify.** These are different jobs and the second one is the one that gets skipped. Confirming a mechanism is easy and feels like verification. The finding still dies if some other path recovers the user, or if the behavior it calls a divergence is the correct one. Name the falsifier, go look for it, and drop what fails.
- **Pre-existing findings are determined in fact-check, not per-lens**: a finding is pre-existing if its file:line isn't part of this branch's diff and the branch didn't newly expose or make it reachable. It's real, but it isn't this PR's to fix, so it ranks last and is never counted as a failure or nit.
- **No metaphors in findings.** No "blast radius", "retry storm", "footgun". Say what happens. Short active sentences, one term per concept.
- Lenses are designed to be quickly skimmable (all under 100 lines)
- Repos in `$GREYBEARD_DATA/sources/` are not working environments—tests/console may not work
- **Always fetch before diffing**: a standalone `git -C {clone} fetch origin main {branch}` (step 1) ensures you have current refs
- **Read the target repo's own docs**: root `CLAUDE.md`/`AGENTS.md` and any `CLAUDE.md`/`README.md` on the path to a touched file go to every lens and context agent. A repo's domain docs are extracted knowledge the repo already wrote; do not review without them.
- **Use three-dot diff**: `git diff origin/main...HEAD` shows only branch changes; two-dot diff (`git diff origin/main`) includes unrelated changes merged to main and will produce misleading results
- **Pull related repos before cross-repo checks**: Stale local copies can cause false positives for breaking changes
- **Prefer the user's own checkout when it exists.** If the branch under review is checked out in the user's cwd as well as under `$GREYBEARD_DATA/sources/`, diff the cwd copy — the data-directory clone may be stale.
- **Follow-ups are expected.** Hold every finding's `file:line`, call path, and suggested fix in working context; print them only when the user names a number.
- **`context/NITS.md` findings go in the nit list**, not the failure list — unless one has a real consequence, in which case promote it to a numbered failure with a full body.
