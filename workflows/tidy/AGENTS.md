# Tidy Workflow

Cleans up what an implementation track left on this machine once its work is merged or abandoned: the git worktree and local branch, the worktree's Docker containers, images, volumes and databases, dev servers started for it, and stray screenshots. It keeps anything still in use and anything holding work that isn't on `origin`.

## Purpose

`implement --worktree`, `validate` and `improve` start sibling worktrees, per-worktree stacks (`origami_<n>_app`, `_test`, `_redis`), per-worktree databases on the shared Postgres, webpack servers, and seed data. Nothing removes them, so they pile up: a 2.7 GB image per stack, a dozen exited containers, databases nobody uses. Tidy finds everything one track created, checks that nothing unrecoverable goes with it, removes it, and reports what it kept and why.

## Inputs

**`tidy`** with one of:
- nothing: the track this thread worked on (its worktree or branch, from the conversation or `bb status`)
- a ticket ID (`PROD-2387`), a branch (`d/prod-2387-onboarding-invite-adults`), or a worktree path
- optionally `in <repo>`, `--dry-run` (list only, remove nothing), `--keep-branch`, `--keep-data` (leave databases and the image)
- or `--ultra`: a machine-wide reset across every track, not just one (see **Ultra mode** below), optionally with `--yes`

The **suffix** names the track's resources: the ticket number (`2387`), or the worktree directory's suffix after `<checkout>-`.

## Outputs

- The resources removed, and those kept with the reason for each.
- Gitignored notes from the worktree (`claude_notes/`) copied into the main checkout's `claude_notes/` before the worktree goes.
- Domain knowledge from the track's threads (answered questions, the reasons behind rules, corrections, terms) written into the knowledge-extraction records and committed in `$GREYBEARD_DATA`.
- No commits or pushes in the repo being tidied, and no remote branch deletion. GitHub deletes merged branches itself; ask before touching a remote.

## Execution

Run the steps in order. `git worktree`, `docker`, and anything that reads other processes need the Bash sandbox off. The sandbox blocks the worktree's `.git/worktrees/<name>` index and the Docker socket, and it hides processes it didn't start.

### 1. Resolve the track

- Main checkout: `git -C <worktree> rev-parse --git-common-dir`, or the repo's checkout under `~/workspace/<repo>`.
- Worktree: `git -C <main> worktree list --porcelain`. Match the path (`<checkout>-<suffix>`) or the branch.
- Branch, its PR (`gh pr list -R <owner>/<repo> --head <branch> --state all --json number,state,mergedAt,mergeCommit`), and the suffix.

### 2. Safety gate: nothing unrecoverable is lost

Each check below must pass before its resource is removed. A failed check keeps that resource and lists it under **Kept**. Never use `git stash` (worktrees share the stash list with the main checkout, and a no-op stash followed by `pop` applies someone else's WIP), `git reset --hard`, or `git checkout -- .` to make a check pass.

- **Worktree is clean.** `git -C <worktree> status --porcelain` shows nothing tracked as modified or added. Untracked files that aren't gitignored are listed and kept unless they're clearly generated.
- **Branch is safe to delete.** One of these:
  - The PR merged, and the merge carries the branch's content: `git diff --stat <branch tip> <merge commit> -- $(git diff --name-only $(git merge-base <branch tip> <merge commit>) <branch tip>)` prints nothing. Squash merges need this; `git branch -d` alone can't tell.
  - The PR is closed unmerged, and the user said the track is abandoned.
  - The local tip equals `origin/<branch>` (nothing unpushed). Otherwise keep the branch and say how many commits only exist locally.
- **Image is unused.** `docker ps -a --filter ancestor=<image id>` lists no container outside this track. Other worktrees reuse each other's images (`app:2387` ran `origami_2658_app`).
- **A database belongs to this track only.** Its name ends in `_<suffix>`, or the track's containers point at it via `DATABASE_URL`.

### 3. Inventory

Find everything the track created. Prefer evidence (mounts, env, names) over guessing:

| Resource | How to find it |
|---|---|
| Repo teardown script | `<worktree>/bin/worktree-teardown`: if it exists, it is the first choice for the stack (step 5) |
| Containers | `docker ps -a --format '{{.Names}}'` matching `_<suffix>_` or `_<suffix>$`, plus any container whose mounts include the worktree path (`docker inspect -f '{{range .Mounts}}{{.Source}} {{end}}'`) |
| Images | tags ending `:<suffix>` (`app:2387`), and any image built only for those containers |
| Volumes / networks | `docker volume ls` and `docker network ls` filtered by the suffix. Never the shared `shared_dev_network` |
| Databases | `docker exec <shared postgres> psql -U postgres -Atc "select datname from pg_database where datname like '%\_<suffix>' escape '\'"`. Start the shared Postgres if it is stopped, and say so |
| Dev servers | processes whose command line includes the worktree path (`ps -axo pid,command`), e.g. `webpack serve --port 44` |
| Notes | `<worktree>/claude_notes/*` (gitignored, so lost with the worktree) |
| Threads | `bb thread list --json` (and `--archived`) entries whose `environmentPath` is the worktree or `environmentBranchName` is the branch, plus this thread when tidy ran with no target. Input to the harvest below |
| Screenshots | `<main>/.playwright-mcp/` and `<main>/*.png` named with the branch slug. Copies already in thread storage stay |

Shared infrastructure is never removed: `origami_postgres`, `origami_redis`, `care_postgres`, `care_redis`, the main checkout's `origami_app` / `care_app`, and other tracks' containers. Seed data the track wrote into shared dev databases (for example CP's dev DB) is reported, not deleted.

### 3b. Harvest domain knowledge

Run steps 1–3 of `${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/HARVEST.md` on the track's threads: pick, read, check. That yields the candidates without writing anything. It reads the worktree's `claude_notes/` and `agent-summary.md`, so it runs before anything is removed. It finds nothing for most tracks, and says so in one line.

### 4. Plan

Print one list: what will be removed, what will be kept (with the failed check or the reason), and the harvest candidates, numbered. With `--dry-run`, stop here.

The `tidy` request is the go-ahead for everything that passed step 2, and for the harvest: it goes in as its own commit in `$GREYBEARD_DATA`, so a wrong entry is one `git revert` away. Ask once, before removing anything, only when an item failed a check and the user might still want it gone: an unpushed branch, a dirty worktree, a closed-unmerged PR.

### 5. Remove

Copy first, delete last:

1. Copy `<worktree>/claude_notes/*` to `<main>/claude_notes/`, without overwriting files that differ.
2. Apply and commit the harvest candidates (HARVEST.md steps 4–5), leaving out any the user struck when tidy asked.
3. Stop the track's dev servers (`kill <pid>`; tell the user this runs outside the sandbox).
4. Stack: run `bin/worktree-teardown` from the worktree when it exists. Otherwise `docker rm -f <containers>`, then `docker volume rm` / `docker network rm` for the track's own.
5. Databases: `dropdb -U postgres --if-exists <name>` inside the shared Postgres container, then re-query to confirm none are left.
6. Images that passed the unused check: `docker rmi <image>`. If Docker reports a conflict, keep the image and name the container using it.
7. Worktree: `git -C <main> worktree remove <path>`. Use `--force` only after step 2 passed, because the untracked files left are gitignored ones already copied. Then `git -C <main> worktree prune`.
8. Branch: `git -C <main> branch -D <branch>`, unless `--keep-branch` was passed.
9. Screenshots in the main checkout named for this branch.

### 6. Report

```
## Tidied <track>
Removed: worktree <path> · branch <name> · containers <n> · databases <n> · image <tag> (<size>) · <other>
Kept: <resource>: <why> (one line each, or "Nothing")
Notes saved: <files copied to claude_notes/>
Knowledge: <HARVEST.md report line per repo, with the commit> (or "Nothing domain-level")
Left alone: <shared or other-track resources the user might expect gone, and why>
```

## Ultra mode (`tidy --ultra`)

Cruft piles up across threads: worktrees for long-merged tickets, exited stacks, orphaned `*_<n>` databases, stale branches, screenshots, forgotten dev servers. `--ultra` runs steps 2–6 for **every** track on the machine at once, then brings the shared dev setup back to a known-good state. It's the same safety gate, applied to more things, plus one rule tidy doesn't need: **anything a live thread is using is kept.**

**Scope:** every repo with a main checkout under `~/workspace` that has sibling worktrees, local branches, or `<repo>_*` / `<prefix>_<n>_*` containers. Today that's `origami_claims` (`origami_*` containers) and `care_platform` (`care_*` containers).

### U1. Find live work. It's kept no matter what

A track is **live** if any of these hold:
- A bb environment points at its path, and that environment has a non-archived thread that is running, or was updated in the last 24 hours. Use `bb environment list --json` for `path`, and `bb thread list --json` for `environmentId`, `status` and `updatedAt`.
- Its worktree had git activity in the last 24 hours: `git -C <wt> log -1 --format=%ct HEAD`, the newest `git reflog` entry, or the mtime of `.git/worktrees/<name>/index`. Worktrees created by subagents aren't bb environments, so this rule is what protects them.
- A container for it is running (`Up`), or a process's command line includes its path.
- Its branch has commits that aren't on `origin`, or its worktree is dirty. These are kept as **not safe** rather than live, but they're kept just the same.

When unsure, keep it and say why.

### U2. Inventory everything else

Classify each item as **remove** (stale and passed the step 2 checks), **keep** (live or failed a check, with the reason), or **report only**:

| Item | Remove when |
|---|---|
| Worktrees (`git worktree list` for each repo) | not live, clean, and the branch is merged (squash-aware) or fully pushed |
| Local branches with no worktree | merged into `origin/main` (squash-aware, step 2) and not the current branch of any checkout. Unpushed branches are kept and listed with their commit count |
| Per-track containers (`<prefix>_<n>_*`) | their worktree is gone or being removed, and they're not `Up` |
| Per-track images (`app:<n>`, `*:<n>test`) | no container in any state references them after the container removals |
| Dangling images (`docker images -f dangling=true`) | always (`docker image prune`, never `-a`) |
| Per-track databases (`*_<n>`) on `origami_postgres` / `care_postgres` | no live track has that suffix |
| Dev servers (webpack, rails, vite) whose cwd or arguments point at a missing or removed worktree | always. Stopping them runs outside the sandbox; say so |
| Screenshots in a main checkout (`.playwright-mcp/`, untracked `*.png` at the root) | untracked and older than 24 hours |
| `git worktree prune`, `git remote prune origin` | always (bookkeeping only) |
| Docker build cache (`docker builder du`) | report the size; prune only if the user says so |
| `git stash list` | report only, never drop. It's shared and holds other people's WIP |
| Main checkouts (branch, dirty files, behind `origin/main`) | report only |

### U3. Plan, ask once, remove

- Print the whole plan grouped by repo: remove / keep (with the reason) / report only, plus the disk it frees (`docker system df` before and after).
- `--ultra` touches many tracks at once, so **ask once** before removing anything, unless `--yes` was passed. `--dry-run` stops after printing.
- Remove in the step 5 order for each track: notes, servers, stack, databases, images, worktree, branch. Then dangling images, then the prunes.

### U4. Back to a good state

After cleanup, make the shared dev setup usable:
- Start the shared infrastructure if it's stopped: `origami_postgres`, `origami_redis`, `care_postgres`, `care_redis`. Wait for Postgres to accept connections.
- For each main checkout that is on `main`, clean, and behind `origin/main`: `git pull --ff-only`. A checkout on another branch, or with changes, is reported and left as it is, because another thread may be using it.
- Bring up each main app stack only if it was running before, or the user asked. Report anything that fails to start, with its last log lines.

### Never, even in ultra

`docker system prune`, `docker image prune -a`, `docker volume prune`: stopped main stacks keep their data in volumes these would delete. Also never dropping stashes, deleting remote branches, touching dirty or unpushed work, switching a main checkout's branch, or removing anything a live thread uses.

### Ultra report

```
## Tidied everything (--ultra)
Freed: <docker system df delta>
Removed: <n> worktrees · <n> branches · <n> containers · <n> images · <n> databases · <n> servers · <n> screenshots
Kept (live): <track>: <why> (one line each)
Kept (not safe): <track>: <unpushed n commits | dirty | closed unmerged>
Good state: <shared infra up/started> · <main checkouts: on main and current | left as-is and why>
Report only: <stashes n> · <build cache size> · <anything odd>
Not harvested: <n> threads of removed tracks never harvested: <ids> (run `harvest knowledge from <ids>`)
```

Ultra doesn't harvest: reading every stale track's threads is slow and mostly finds nothing. It lists the removed tracks' threads that aren't in any repo's `thread_harvests`, so they can be harvested on purpose.

## Components

Single-file workflow: no lenses, pipeline stages, or templates.

## Notes

- origami_claims worktree stacks so far (no `bin/worktree-setup`, so they're hand-built): containers `origami_<n>_app` / `_test` / `_redis`; image `app:<n>`; databases `origami_claims_development_<n>`, `reverse_etl_development_<n>`, `origami_test_<n>`, `fairhealth_test_<n>`, `pricer_test_<n>`, `ihq_test_<n>`, `reverse_etl_test_<n>` on `origami_postgres`.
- `git worktree remove --force` deletes gitignored files (notes, the `client/node_modules` symlink). That is why step 5 copies notes first.
- `last-reviewed-sha.sh` and the code-review run records live in `$GREYBEARD_DATA`, not in the worktree, so tidying never loses review history.
