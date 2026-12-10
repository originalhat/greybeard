---
name: tidy
description: >-
  Clean up what an implementation track left on this machine once it's merged
  or abandoned: worktree, local branch, Docker containers, images, volumes,
  per-worktree databases, dev servers and stray screenshots. Use when the user
  says "tidy", "/tidy", "tidy PROD-2387", "clean up locally", "tear down the
  worktree", "clean up after this ticket", or "remove the stack for <branch>".
  Checks first that nothing unrecoverable or still in use goes; never stashes,
  resets or deletes remote branches. Before removing anything it copies
  gitignored notes, harvests the track's threads into the domain records, and
  sorts the track's memory notes (repo gotchas go out as a draft agent-docs
  PR). `--dry-run`, `--keep-branch`, `--keep-data`. `--ultra` ("tidy
  everything", "reset my local setup", "clean up all the cruft") does every
  track on the machine, keeps what live threads use, asks once (`--yes`
  skips), and restores shared Postgres, Redis and main checkouts.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Tidy

Run `${CLAUDE_PLUGIN_ROOT}/workflows/tidy/AGENTS.md`.

**Trigger:** `tidy [<ticket | branch | worktree path>] [in <repo>] [--dry-run] [--keep-branch] [--keep-data]`. With no target, it tidies the track this thread worked on. `tidy --ultra [--dry-run] [--yes]` does every track on the machine (see **Ultra mode** in the workflow).

That file holds the whole procedure: resolve the track → safety gate (clean worktree, merged-or-pushed branch, image unused elsewhere) → inventory by suffix, mounts and env → harvest the track's threads for domain knowledge → one plan list → remove (notes copied and harvest committed first, branch deleted last) → a short report of what was removed and what was kept, with the reason for each.
