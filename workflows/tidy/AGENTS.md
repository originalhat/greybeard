# Tidy Workflow

Cleans up what an implementation track left on this machine once its work is merged or abandoned: the git worktree and local branch, the worktree's Docker containers, images, volumes and databases, dev servers started for it, and stray screenshots. It keeps anything still in use and anything holding work that isn't on `origin`.

## Purpose

`implement --worktree`, `validate` and `improve` start sibling worktrees, per-worktree stacks (`<prefix>_<n>_app`, `_test`, `_redis`), per-worktree databases on the shared Postgres, webpack servers, and seed data. Nothing removes them, so they pile up: a 2.7 GB image per stack, a dozen exited containers, databases nobody uses. Tidy finds everything one track created, checks that nothing unrecoverable goes with it, removes it, and reports what it kept and why.

## Inputs

**`tidy`** with one of:
- nothing: the track this thread worked on (its worktree or branch, from the conversation or `bb status`)
- a ticket ID (`ENG-2387`), a branch (`eng-2387-invite-adults`), or a worktree path
- optionally `in <repo>`, `--dry-run` (list only, remove nothing), `--keep-branch`, `--keep-data` (leave databases and the image)
- or `--ultra`: a machine-wide reset across every track, not just one (see **Ultra mode** below), optionally with `--yes`

The **suffix** names the track's resources: the ticket number (`2387`), or the worktree directory's suffix after `<checkout>-`.

## Outputs

- The resources removed, and those kept with the reason for each.
- Gitignored notes from the worktree (`claude_notes/`) copied into the main checkout's `claude_notes/` before the worktree goes.
- Domain knowledge from the track's threads (answered questions, the reasons behind rules, corrections, terms) written into the knowledge-extraction records and committed in `$GREYBEARD_DATA`.
- The track's Claude Code memory notes sorted out (step 3c): repo gotchas in a draft docs PR, domain facts with the harvest, team policy in the overlays, workflow lessons in the plugin's workflows, and the rest deleted or kept.
- No commits to the track's branch and no remote branch deletion. The only push to the repo being tidied is the new docs branch from step 3c. GitHub deletes merged branches itself; ask before touching any other remote.

## Execution

Run the steps in order. `git worktree`, `docker`, and anything that reads other processes need the sandbox off. The sandbox blocks the worktree's `.git/worktrees/<name>` index and the Docker socket, and it hides processes it didn't start.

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
- **Image is unused.** `docker ps -a --filter ancestor=<image id>` lists no container outside this track. Other worktrees reuse each other's images (`app:2387` running `myapp_2658_app`).
- **A database belongs to this track only.** Its name ends in `_<suffix>`, or the track's containers point at it via `DATABASE_URL`.

### 3. Inventory

Find everything the track created. Prefer evidence (mounts, env, names) over guessing:

| Resource | How to find it |
|---|---|
| Repo teardown script | `<worktree>/bin/worktree-teardown`: if it exists, it is the first choice for the stack (step 5) |
| Containers | `docker ps -a --format '{{.Names}}'` matching `_<suffix>_` or `_<suffix>$`, plus any container whose mounts include the worktree path (`docker inspect -f '{{range .Mounts}}{{.Source}} {{end}}'`) |
| Images | tags ending `:<suffix>` (`app:2387`), and any image built only for those containers |
| Volumes / networks | `docker volume ls` and `docker network ls` filtered by the suffix. Never a shared network (the overlay names it) |
| Databases | `docker exec <shared postgres> psql -U postgres -Atc "select datname from pg_database where datname like '%\_<suffix>' escape '\'"`. Start the shared Postgres if it is stopped, and say so |
| Dev servers | processes whose command line includes the worktree path (`ps -axo pid,command`), e.g. `webpack serve --port 44` |
| Notes | `<worktree>/claude_notes/*` (gitignored, so lost with the worktree) |
| Threads | `bb thread list --json` (and `--archived`) entries whose `environmentPath` is the worktree or `environmentBranchName` is the branch, plus this thread when tidy ran with no target. Input to the harvest below |
| Memory notes | `scripts/track-memory.sh --checkout <main> --ticket <ID> --branch <branch> --since <earliest thread createdAt>`: one line per note with why it matched (`ticket`, `branch`, `changed`). Input to step 3c |
| Screenshots | `<main>/.playwright-mcp/` and `<main>/*.png` named with the branch slug. Copies already in thread storage stay |

Shared infrastructure is never removed: the shared Postgres and Redis containers, each main checkout's app container, and other tracks' containers. Their names are in `$GREYBEARD_DATA/overlays/tidy/context.md`; with no overlay, treat any container without a track suffix as shared. Seed data the track wrote into a shared dev database is reported, not deleted.

### 3b. Harvest domain knowledge

Run steps 1–3 of `${GREYBEARD_ROOT}/workflows/knowledge-extraction/HARVEST.md` on the track's threads: pick, read, check. That yields the candidates without writing anything. Its **PHI first** rule comes before everything else: nothing that identifies a member or patient goes into the records. Bedrock threads are harvested too, read by a child thread on Bedrock that returns only PHI-free candidates (HARVEST.md, Bedrock threads); the `tidy` request is the go-ahead to start it. It reads the worktree's `claude_notes/` and `agent-summary.md`, so it runs before anything is removed. It finds nothing for most tracks, and says so in one line.

### 3c. Sweep memory

Claude Code writes what it learns during a track to memory (`~/.claude/projects/<encoded path>/memory/`), and nothing removes it: ticket progress outlives the ticket, and repo gotchas stay on one machine instead of reaching the team. Read each note step 3 found. A note matched only as `changed` belongs to this track only if it is about this work; leave notes about other tracks alone. Sort each one:

| Kind | Example | Goes to |
|---|---|---|
| **Ticket state** | progress, PR numbers, flag status for this track | deleted: step 2 showed the work merged or abandoned. A follow-up still owed (a flag flip, a re-run, a cleanup) is listed under **Kept** with the note |
| **Repo gotcha** | a command, test or CI quirk, how the local stack behaves | the docs PR below |
| **Domain fact** | a business rule, vendor behavior, the reason behind a rule | a harvest candidate (3b), in the same commit |
| **Workflow lesson** | how a greybeard workflow should behave | an edit to the plugin's workflow files, generalized: the repo is public, so no team, repo, ticket or vendor names |
| **Team policy** | ownership, data classification, a vendor agreement, an accepted risk | `$GREYBEARD_DATA/overlays/`, the file that covers it |
| **Personal** | the user's own setup, access or preferences | kept |
| **Already recorded, or untrue** | the target already says it, or `origin/main` shows otherwise | deleted |

**Docs PR.** Repo gotchas go out as their own small draft PR, so they reach every teammate's agent next to the work they came from:
- Base: the track's branch if its PR is still open, so the docs PR stacks on it (GitHub retargets it to `main` when that PR merges); otherwise `origin/main`.
- Branch `<track branch>-agent-docs`, in a temporary worktree at `<main>-agent-docs` that step 5 removes after the push. Never commit to the track's own branch.
- Check each gotcha against the base before writing it, and drop what is no longer true. Put it in the most specific existing agent doc (`AGENTS.md`, or `CLAUDE.md` where the repo uses that), in its existing section and voice, inside any size limit the repo sets. If the repo has no agent doc, add a root `AGENTS.md` and a `CLAUDE.md` containing `@AGENTS.md`.
- No personal emails, IDs, credentials, people's names or machine paths. Point at seeds or docs for logins.
- Title says what changes, with no ticket ID. The body follows the user's PR description rules.

### 4. Plan

Print one list: what will be removed, what will be kept (with the failed check or the reason), the harvest candidates, and the memory sweep (each note: its kind and where it goes), numbered. With `--dry-run`, stop here.

The `tidy` request is the go-ahead for everything that passed step 2, for the harvest, and for the memory sweep: each lands as its own commit or draft PR, so a wrong entry is one `git revert` or one closed PR away. Ask once, before removing anything, only when an item failed a check and the user might still want it gone: an unpushed branch, a dirty worktree, a closed-unmerged PR.

### 5. Remove

Copy first, delete last:

1. Copy `<worktree>/claude_notes/*` to `<main>/claude_notes/`, without overwriting files that differ.
2. Apply and commit the harvest candidates (HARVEST.md steps 4–5), leaving out any the user struck when tidy asked.
3. Land the memory sweep, leaving out any notes the user struck:
   - Repo gotchas: commit in the docs worktree, push `<track branch>-agent-docs`, `gh pr create --draft --base <base>`, then `git worktree remove` the docs worktree (sandbox off).
   - Team policy: commit with `scripts/commit-data.sh "tidy: <track> policy from memory" <overlay paths>`.
   - Workflow lessons: when `${GREYBEARD_ROOT}` is a git checkout, commit them there; push only if the user's instructions say greybeard pushes. Otherwise list them in the report and keep the note.
   - Then delete every note that landed or was sorted for deletion. Claude Code's sandbox blocks shell writes under `~/.claude/projects`, so `rm` runs outside it. Remove each deleted note's line from that folder's `MEMORY.md` with the file-edit tool (Edit in Claude Code).
4. Stop the track's dev servers (`kill <pid>`; tell the user this runs outside the sandbox).
5. Stack: run `bin/worktree-teardown` from the worktree when it exists. Otherwise `docker rm -f <containers>`, then `docker volume rm` / `docker network rm` for the track's own.
6. Databases: `dropdb -U postgres --if-exists <name>` inside the shared Postgres container, then re-query to confirm none are left.
7. Images that passed the unused check: `docker rmi <image>`. If Docker reports a conflict, keep the image and name the container using it.
8. Worktree: `git -C <main> worktree remove <path>`. Use `--force` only after step 2 passed, because the untracked files left are gitignored ones already copied. Then `git -C <main> worktree prune`.
9. Branch: `git -C <main> branch -D <branch>`, unless `--keep-branch` was passed.
10. Screenshots in the main checkout named for this branch.

### 6. Report

```
## Tidied <track>
Removed: worktree <path> · branch <name> · containers <n> · databases <n> · image <tag> (<size>) · <other>
Kept: <resource>: <why> (one line each, or "Nothing")
Notes saved: <files copied to claude_notes/>
Knowledge: <HARVEST.md report line per repo, with the commit> (or "Nothing domain-level")
Memory: <n> notes · deleted <n> · docs PR <url> (<n> gotchas) · policy <commit> · workflow <commit | proposals> · kept <n>: <why> (or "No notes for this track")
Left alone: <shared or other-track resources the user might expect gone, and why>
```

## Ultra mode (`tidy --ultra`)

Cruft piles up across threads: worktrees for long-merged tickets, exited stacks, orphaned `*_<n>` databases, stale branches, screenshots, forgotten dev servers. `--ultra` runs steps 2–6 for **every** track on the machine at once, then brings the shared dev setup back to a known-good state. It's the same safety gate, applied to more things, plus one rule tidy doesn't need: **anything a live thread is using is kept.**

**Scope:** every repo with a main checkout under `~/workspace` that has sibling worktrees, local branches, or `<repo>_*` / `<prefix>_<n>_*` containers. The overlay lists today's repos and their container prefixes.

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
| Per-track databases (`*_<n>`) on the shared Postgres containers | no live track has that suffix |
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
- Start the shared infrastructure (from the overlay) if it's stopped. Wait for Postgres to accept connections.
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
Memory not swept: <n> notes name removed tracks: <ticket: n, …> (run `tidy <ticket>` for one, or sort them by hand)
```

Ultra doesn't harvest or sweep memory: reading every stale track's threads is slow and mostly finds nothing, and a docs PR per track is noise. It lists the removed tracks' threads that aren't in any repo's `thread_harvests`, and counts each removed track's memory notes with `scripts/track-memory.sh`, so either can be done on purpose.

## Components

| Path | Contents |
|------|----------|
| `scripts/track-memory.sh` | Lists a track's memory notes and why each matched (tests in `scripts/test/`) |

## Notes

- Hand-built worktree stacks (repos with no `bin/worktree-setup`) and their database names are listed per repo in the overlay.
- `git worktree remove --force` deletes gitignored files (notes, the `client/node_modules` symlink). That is why step 5 copies notes first.
- `last-reviewed-sha.sh` and the code-review run records live in `$GREYBEARD_DATA`, not in the worktree, so tidying never loses review history.
