# Step 6: Hero mode (`--hero`)

**Who:** the parent, for the whole run. It replaces the batch branch (AGENTS.md preflight 6), the PR step and the validate in `05-finish.md`.
**Input:** `improve --hero [--rounds N]`, default and cap **10** rounds, so at most 10 PRs a night
**Output:** up to 10 independent PRs off main, all green in CI and validated together on a throwaway train branch, plus a morning digest. Then, once Devin says ship, `/deploy <app> train` takes them to staging and production.

Hero is built to run unattended overnight. Devin oversees the deploy in the morning. Nothing reaches main, staging or production without him.

## 0. Known flaky tests go first

In preflight, after the hotspots, pull CircleCI's project-wide flaky-test report (the CircleCI MCP's `find_flaky_tests` with `projectSlug: gh/origami-medical/{repo}`). Each test it lists that still exists on `origin/main` and isn't already frozen or guarded becomes a candidate: `label: safe`, `value: high`, `kind: flaky`, with the failure message as evidence. Round 1 builds them as one candidate when they fit the scope gate; otherwise one round per file group. A flaky test that has blocked a deploy outranks everything else in the backlog.

**Why:** on 2026-12-03 the train merged green, then main's CI failed on the ReferralPacketPanel double-click test, a known flake that had already needed a rerun on #1195. That blocked the automatic staging deploy until Devin re-triggered CI. The flake turned out to be a real double-submit bug.

## 1. Rounds: one branch and one PR each

Each round runs `01-slice.md` through `04-build.md` as usual (one subagent per round, one at a time, never in parallel), with these changes:

- **Its own branch off main.** Before round `k`, the parent runs `git fetch origin main` then `git switch --no-track -c improve/{date}-r{k} origin/main` in the run's worktree. Hero always uses a worktree. The round base is `origin/main`.
- **Claimed files.** `runs/{run}/claimed.txt` lists every file an earlier round changed. The brief tells the round to pick only a candidate that changes none of them. The parent runs the gate with `scope-gate.sh --claimed runs/{run}/claimed.txt`, and a round that fails it is parked. Once a round passes, append its `git diff --name-only origin/main...HEAD` to `claimed.txt`. Because the PRs share no files, they can't conflict, and any bug validate finds traces back to exactly one PR.
- **No migrations.** The scope gate already blocks them.
- **No per-round validate.** One validate covers the train (section 3).
- **Push and open the PR as soon as the round's checks pass** (AGENTS.md round step 3 plus the reviewed-SHA check), and only after the round agent's final completion notification. An agent "resumed with late messages" can still commit, so wait for that notification before pushing. Open it as a draft PR in the global PR format, titled by what it changes for the people who use the page. Start the next round right away; don't wait for CI.

Stop after 10 rounds, or earlier if `pick-slice.sh` has nothing left or every candidate that remains touches claimed files.

## 2. CI

After the last round, wait for every PR's checks (`gh pr checks <n> --watch`, one at a time).

- **Green:** it boards the train.
- **Failed in a test the PR's diff doesn't touch:** rerun the failed job once, then wait again. A test counts as touched when its file, or the app file it covers, is in `git diff --name-only origin/main...<branch>`. To name the failing test, use the CircleCI MCP's `find_flaky_tests` (project-wide) and match the failure to the PR by the timestamps in its message (sidekiq `at`, JWT server time) or by file. The per-job tools (`get_job_test_results`, `get_build_failure_logs`) error with `next_page_token` on this project, and the CLI token is off limits. A failure you can't name is still rerun once, and the digest says it's unnamed. Record each rerun for the digest. If it is green on the rerun, it boards, and the flaky test is filed as a defect (`templates/LINEAR-TICKET.md`, Low unless it blocks deploys often).
- **Failed again, or failed in a test it does touch:** it stays off the train. Fix it test-first on its branch only if the fix is small and clearly the round's own bug; otherwise list it under **Needs you**.

## 3. The train

1. Run `scripts/build-train.sh improve/{date}-train <green branches in round order>` in the worktree. A `dropped:` line means two rounds touched the same lines anyway. Leave that one off and list it.
2. Run the full suites on the train, on the run's stack: rspec in `care_app` (`-e RAILS_ENV=test`), and jest, tsc and eslint on the host (the worktree render check memory explains why). Also push the train branch to CI with no PR. CI is the source of truth; local runs just fail faster. Delete the remote train branch after the deploy.
3. **One validate on the train.** Run `validate --check-only` with criteria built from every round's **Behavior to validate**. For each endpoint a behavior-preserving round touched, include a **main-vs-train comparison**: the same dev data, the response on main's code and on the train's code, plus the query count for each. Get main's code with `git show origin/main:<file> > <file>` for that round's app files, then restore them with `git show HEAD:<file> > <file>` (`git checkout` can't write the worktree's index inside the sandbox). Mask values that change on every request (Active Storage signed URLs, timestamps generated at request time). The JSON must be identical, and the query count must not go up for any realistic fixture. Include one where the patient wrote the messages: in the 2026-12-02 trial, a round's own spec passed while the patient-authored case got slower.
4. **A bug validate finds** belongs to the round whose files are on its repro path. Fix it test-first on that round's branch and push. Then rebuild the train under a new name and re-run step 2 and that bug's repro. If it's not fixable in one pass, drop that PR from the train.
5. **Leave the PRs as drafts.** In Claude Code, the auto-mode classifier denies `gh pr ready` on an unattended run. The deploy skill's train mode marks them ready when Devin says ship. Never merge them.
6. **Free the stack slot.** Once validate's bugs are fixed, run `bin/worktree-teardown` from the run's worktree. Nothing after this needs the stack; validate's reports and screenshots are already saved. On 2026-12-03 the kept stack held the last free slot, and the next ticket had to borrow the run's worktree.

## 4. Morning digest

One message, the last thing the run does. Release the lock first.

```
## Ready to ship: {N} PRs · train {sha} green in CI · validate {pass}/{N}
| PR | What changes | Perf (before → after) | Validate | CI |
|----|--------------|-----------------------|----------|----|
| [#…](url) | {one line, user terms} | {measure} | pass | green{, 1 flake rerun} |

## Left off the train
{N}. #… {why: CI, conflict, validate bug not fixed} | Nothing.

## Tickets filed
{flaky tests and defects}

Claim the deploy lock and say ship to run `/deploy {app} train {PR numbers}`.
```

## 5. Ship (morning, supervised)

When Devin says ship, run the deploy skill's train mode with the train's PR numbers in round order. It marks them ready first. Its staging gate only checks that the deploy succeeded, because staging traffic is too sparse to watch. Production waits for his explicit "go to prod". Expect the classifier to deny the watcher's production push even then, as it did on 2026-12-02 and 2026-12-03; the staging gate hands Devin the exact command to run himself. The post-production hour is the real check: watch errors and p95 on the touched endpoints against that night's `hotspots.tsv` baseline (deploy skill, train mode). A regression gets a proposed revert of that one PR, never an automatic one.

Then run `05-finish.md` section 7 cleanup. Keep the worktree until the deploy is done.
