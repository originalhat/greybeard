---
name: tidy
description: >-
  Clean up what an implementation track left on this machine once its work is
  merged or abandoned: the git worktree and local branch, the worktree's Docker
  containers, images, volumes and per-worktree databases, dev servers started
  for it, and stray screenshots, after copying its gitignored notes. Use when
  the user says "tidy", "/tidy", "tidy PROD-2387", "clean up locally", "tear
  down the worktree", "clean up after this ticket", or "remove the stack for
  <branch>". Checks first that the worktree is clean and the branch's content
  is merged (squash-aware) or pushed, keeps anything still used by another
  worktree (shared images, shared Postgres and Redis), never stashes or resets,
  and never deletes remote branches. `--dry-run` lists without removing;
  `--keep-branch` and `--keep-data` narrow it. Before removing anything it
  harvests the track's threads for domain knowledge (answered questions,
  reasons behind rules, corrections, terms) into the knowledge-extraction
  records, committed in the data repo, and sweeps the Claude Code memory notes
  the track left: ticket progress is deleted, repo gotchas go out as a draft
  agent-docs PR (stacked on the track's PR while it's open), and domain facts,
  team policy and workflow lessons go where they belong. `--ultra` (also "tidy
  everything", "reset my local setup", "clean up all the cruft") resets the
  whole machine: every stale worktree, branch, per-worktree stack, image,
  database, dev server and screenshot across repos. It keeps anything a live
  thread is using, asks once before removing (`--yes` skips), and brings the
  shared Postgres and Redis and up-to-date main checkouts back to a good state.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Tidy

Run `${CLAUDE_PLUGIN_ROOT}/workflows/tidy/AGENTS.md`.

**Trigger:** `tidy [<ticket | branch | worktree path>] [in <repo>] [--dry-run] [--keep-branch] [--keep-data]`. With no target, it tidies the track this thread worked on. `tidy --ultra [--dry-run] [--yes]` does every track on the machine (see **Ultra mode** in the workflow).

That file holds the whole procedure: resolve the track → safety gate (clean worktree, merged-or-pushed branch, image unused elsewhere) → inventory by suffix, mounts and env → harvest the track's threads for domain knowledge → one plan list → remove (notes copied and harvest committed first, branch deleted last) → a short report of what was removed and what was kept, with the reason for each.
