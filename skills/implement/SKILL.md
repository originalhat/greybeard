---
name: implement
description: >-
  Turn a ticket or a set of requirements into working, tested, reviewed, and
  validated code on a branch. Use when the user says "implement <ticket>", "implement this
  ticket", "build <feature>", "implement these requirements", or gives a Linear
  issue URL/ID, a JIRA ticket URL/ID, a GitHub issue URL, or pasted freeform
  requirements to build, optionally `in <repo>`, or a list of them, worked one
  at a time. An implementer subagent writes the code and makes every later fix;
  review and validate run in agents separate from it. Pass `--worktree` to work in
  a sibling git worktree, with its own local stack via the repo's
  `bin/worktree-setup` when present. Investigates the target codebase, implements
  test-first (red then green, testing behavior not implementation), commits,
  then runs a code review and then `validate` (exploratory QA) on that
  commit, with a one-screenshot render check for UI changes (`--skip-ui` skips
  the browser; `--no-validate` skips QA). One fix pass applies the safe review
  fixes, fixes validate's bugs test-first, and takes the agent's own
  recommendation on judgment calls; a scoped `review --fix` covers only those
  fixes. Asks mid-run only what changes what gets built, and ends with one
  list of decisions to answer by number. A stacked branch (`--base`) skips
  validate; validate the stack once with `validate --stack`. Picks the smallest
  design that meets the acceptance criteria and reports the alternative as not
  built. For a Linear issue, attaches an agent-summary.md to it as the point of
  record. Never pushes or opens a PR unless `--pr` is passed, which opens a
  draft. `--turbo` (or "quick prototype", "spike this idea", "hack it
  together") builds a fast local prototype instead: no questions, no tests,
  no code review, no validate, one smoke check, one `Prototype:` commit, a list of
  assumptions and shortcuts; never pushed. Re-running without `--turbo` on
  that branch hardens it.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Implement

Ticket or requirements in; a test-first, reviewed, validated branch and one list of decisions out.

**Trigger:** `implement <Linear issue | Jira ticket URL | ticket ID | GitHub issue URL | freeform requirements>`, optionally `in <repo-name>`, `--worktree` (with optional `--base <branch>` for stacked work), `--skip-ui`, `--no-validate`, `--pr`, `--turbo`.

`--turbo` is a quick prototype to try an idea: after intake, the main thread
builds it directly, with no scope questions, tests, review, or validate, checks
the core path once, and makes one `Prototype: ` commit. It is never pushed.
Running `implement` again without `--turbo` on that branch hardens it.

**Run:** execute `${CLAUDE_PLUGIN_ROOT}/workflows/implement/AGENTS.md`.

The main thread orchestrates and never edits code: one `implementer` subagent
writes it and takes every fix after review, validate, and the human's answers.
A list of issues runs one issue at a time, each with its own agents.

`--worktree` leaves the main checkout alone: the branch lives in a sibling
worktree (`<checkout>-<ticket>`), every step runs from there against that
worktree's own stack, and the worktree and stack are left up for the human.

That file holds the full pipeline: intake → investigate → TDD (red, green,
refactor, one behavior at a time) → commit → review, render check, then validate on the same commit
(`${CLAUDE_PLUGIN_ROOT}/workflows/code-review/AGENTS.md`, then
`${CLAUDE_PLUGIN_ROOT}/workflows/validate/AGENTS.md`) → one fix pass with
optimistic decisions → scoped `review --fix` via
`${CLAUDE_PLUGIN_ROOT}/workflows/review-fix/AGENTS.md` and `validate
--check-only` → one closing list of decisions → draft PR only with `--pr` →
`agent-summary.md` attached to the Linear issue.

Needs the `Linear` MCP for Linear issues, the `atlassian` MCP for JIRA tickets,
and `gh` for GitHub issues; none for freeform requirements.
