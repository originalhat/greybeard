# Step 6: Hero mode (`--hero`)

**Who:** the parent, for the whole run. It replaces the batch branch (AGENTS.md preflight 6), the PR step and the validate in `05-finish.md`.
**Input:** `improve --hero [--rounds N]`, default and cap **10** rounds, so at most 10 PRs a night
**Output:** up to 10 independent PRs off main, all green in CI and validated together on a throwaway train branch, plus a morning digest. Then, once the human says ship, the team's deploy skill takes them to staging and production in train mode.

Hero is built to run unattended overnight. The human oversees the deploy in the morning. Nothing reaches main, staging or production without them. The deploy skill's name, the repo's suite commands and its CI quirks are in `$GREYBEARD_DATA/overlays/improve/context.md`; without a deploy skill there, the digest lists the PRs and stops.

## 0. Known flaky tests go first

In preflight, after the hotspots, pull CircleCI's project-wide flaky-test report (the CircleCI MCP's `find_flaky_tests` with the repo's CircleCI project from `$GREYBEARD_DATA/overlays/repos.md`; no project there, skip this section in one line). Each test it lists that still exists on `origin/main` and isn't already frozen or guarded becomes a candidate: `label: safe`, `value: high`, `kind: flaky`, with the failure message as evidence. Round 1 builds them as one candidate when they fit the scope gate; otherwise one round per file group. A flaky test that has blocked a deploy outranks everything else in the backlog.

**Why:** a known flake that already needed reruns can fail main's CI after the train merges green, which blocks the automatic staging deploy. Flakes can also be real bugs (a double-submit, for one).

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
- **Failed in a test the PR's diff doesn't touch:** rerun the failed job once, then wait again. A test counts as touched when its file, or the app file it covers, is in `git diff --name-only origin/main...<branch>`. To name the failing test, use the CircleCI MCP (the overlay notes which of its tools work on this project) and match the failure to the PR by the timestamps in its message (sidekiq `at`, JWT server time) or by file. A failure you can't name is still rerun once, and the digest says it's unnamed. Record each rerun for the digest. If it is green on the rerun, it boards, and the flaky test is filed as a defect (`templates/LINEAR-TICKET.md`, Low unless it blocks deploys often).
- **Failed again, or failed in a test it does touch:** it stays off the train. Fix it test-first on its branch only if the fix is small and clearly the round's own bug; otherwise list it under **Needs you**.

## 3. The train

1. Run `scripts/build-train.sh improve/{date}-train <green branches in round order>` in the worktree. A `dropped:` line means two rounds touched the same lines anyway. Leave that one off and list it.
2. Run the full suites on the train, on the run's stack: the repo's full test, type and lint commands (the overlay names where each runs). Also push the train branch to CI with no PR. CI is the source of truth; local runs just fail faster. Delete the remote train branch after the deploy.
3. **One validate on the train.** Run `validate --check-only` with criteria built from every round's **Behavior to validate**. For each endpoint a behavior-preserving round touched, include a **main-vs-train comparison**: the same dev data, the response on main's code and on the train's code, plus the query count for each. Get main's code with `git show origin/main:<file> > <file>` for that round's app files, then restore them with `git show HEAD:<file> > <file>` (`git checkout` can't write the worktree's index inside the sandbox). Mask values that change on every request (Active Storage signed URLs, timestamps generated at request time). The JSON must be identical, and the query count must not go up for any realistic fixture. Include a fixture where the other party authored the records: a round's own spec can pass while that case gets slower.
4. **A bug validate finds** belongs to the round whose files are on its repro path. Fix it test-first on that round's branch and push. Then rebuild the train under a new name and re-run step 2 and that bug's repro. If it's not fixable in one pass, drop that PR from the train.
5. **Leave the PRs as drafts.** In Claude Code, the auto-mode classifier denies `gh pr ready` on an unattended run. The deploy skill's train mode marks them ready when the human says ship. Never merge them.
6. **Free the stack slot.** Once validate's bugs are fixed, run the repo's stack teardown (`bin/worktree-teardown` when present) from the run's worktree. Nothing after this needs the stack; validate's reports and screenshots are already saved. A kept stack can hold the last free slot the next ticket needs.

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

Say ship to run {the deploy skill, train mode, with these PR numbers}.
```

## 5. Ship (morning, supervised)

When the human says ship, run the deploy skill's train mode with the train's PR numbers in round order. It marks them ready first. Production waits for their explicit "go to prod". Expect the auto-mode classifier to deny an unattended production push even then; hand the human the exact command to run themselves. The post-production hour is the real check: watch errors and p95 on the touched endpoints against that night's `hotspots.tsv` baseline (deploy skill, train mode). A regression gets a proposed revert of that one PR, never an automatic one.

Then run `05-finish.md` section 7 cleanup. Keep the worktree until the deploy is done.
