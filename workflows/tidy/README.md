# Tidy

Cleans up what an implementation track left on your machine once it's merged or abandoned. `implement --worktree`, `validate`, and `improve` start worktrees, per-worktree Docker stacks and databases, and dev servers. Nothing else removes them, so they pile up. Tidy finds everything one track created, checks that nothing unrecoverable goes with it, removes it, and tells you what it kept and why.

```
tidy
tidy ENG-2387
tidy <branch | worktree path> [in <repo>]
tidy --dry-run
tidy --ultra [--dry-run] [--yes]
```

## What it removes

- The worktree and local branch
- The worktree's Docker containers, images, volumes, and per-worktree databases
- Dev servers started for it
- Stray screenshots

Before removing anything, it copies the worktree's gitignored notes into the main checkout and [harvests](../knowledge-extraction/HARVEST.md) domain knowledge from the track's threads into the knowledge-extraction records. Bedrock threads are included: a child thread on Bedrock reads them and passes back only facts with no PHI in them.

It also sweeps the Claude Code memory notes the track left. It deletes ticket progress, since the work has shipped. Repo gotchas go out as a small draft PR to the repo's agent docs, stacked on the track's PR if that's still open, otherwise based on `main`. Domain facts go into the harvest, team policy into the private overlays, and workflow lessons into greybeard. Personal notes stay.

## What it keeps

A safety gate keeps anything unrecoverable or still in use: a dirty worktree, a branch whose content isn't on `origin` (squash-aware), or an image another worktree still runs. It never stashes or resets, and never deletes remote branches.

## Options

| Flag | Effect |
|------|--------|
| `--dry-run` | List what would go, remove nothing |
| `--keep-branch` | Leave the local branch |
| `--keep-data` | Leave the databases and image |
| `--ultra` | Do the same for every track on the machine. Anything a live thread uses is kept; it asks once before removing (`--yes` skips), then restarts shared Postgres and Redis and fast-forwards clean main checkouts |

Full agent instructions: [`AGENTS.md`](AGENTS.md).
