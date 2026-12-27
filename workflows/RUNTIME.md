# Runtime conventions

The workflows are written for any coding agent: Claude Code, Codex, Pi, or another that reads `SKILL.md` and `AGENTS.md`. Every skill points here before its workflow. These conventions say how to read the parts of a workflow that depend on what your agent can do.

## Paths

`${GREYBEARD_ROOT}` is the greybeard checkout: the directory that holds `workflows/`, `scripts/` and `skills/`. The skill that sent you here names it. In shell commands, write the absolute path yourself; don't count on an environment variable being set.

`$GREYBEARD_DATA` is the private data directory, default `~/.greybeard-data`.

## Model tiers

Workflows name a tier, never a model:

| Tier | Use | Claude | Other agents |
|------|-----|--------|--------------|
| **fast** | Mechanical reads and summaries, graders | Haiku | the provider's smallest current model |
| **mid** | Most subagents: lenses, scouts, inventories, executors | Sonnet | the provider's default coding model |
| **top** | Judgment: fact-checking, planning, synthesis, the main thread | Opus | the provider's strongest current model |

When your agent can't choose a model per subagent, run everything on the session's model.

## Subagents

Where a workflow says to start subagents (one per lens, per thread, per item), give each its own brief and collect its output in the format the workflow asks for.

- **Parallel** ("together", "in one message", "in parallel"): start them at once if your agent can, and wait for all of them before the next step.
- **Background** (the workflow keeps working while they run): if your agent can't, run them in the foreground first.
- **No subagents at all:** do each one yourself, one at a time, in a fresh section of your work. Hold each to its own brief and output format, and don't let one's findings shape the next: that independence is why the workflow split them.
- A named subagent type (for example `general-purpose`) means a capable agent with every tool. Use your agent's equivalent.

## Tools

- `mcp__<server>__<tool>` names an MCP tool in Claude Code's naming: server `<server>`, tool `<tool>` (for example `mcp__Linear__list_issues` is the Linear server's `list_issues`). Call the same tool through your agent's MCP support. If that server isn't connected, say so and take the workflow's stated fallback.
- **Asking the user** (AskUserQuestion in Claude Code): ask in plain text with numbered options when your agent has no question tool.
- **Reading and editing files** (Read, Edit, Write): use your agent's file tools, or the shell.
- **Browser:** follow `workflows/validate/BROWSER.md`. It drives bb's browser automation, so browser steps need the agent to run inside bb.

## Sandbox

Some steps run git worktree commands, Docker, or reads of other processes, which a sandboxed shell blocks. A workflow says "sandbox off" for those; if your agent has no sandbox, ignore the note. If a command fails with a permission error, retry it the way your agent allows and tell the user.

## Hooks

Greybeard wires these scripts as Claude Code hooks:
- `hooks/warn-unreviewed-push.sh` warns before a push that has no review record.
- `hooks/deny-wide-find.sh` refuses a `find` that starts at `/` or the home directory.
- `hooks/sync-skills-if-changed.sh` re-syncs the skills.
- `hooks/hooks.json` creates the data directories.

On another agent, run the first before pushing and `skills/sync-local.sh` after changing a skill, and create the data directories once (root `CLAUDE.md`, Data Directory).
