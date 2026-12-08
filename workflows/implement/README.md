# Implement

Hand it a ticket or a set of requirements; get back working, tested, reviewed, and validated code on a branch, plus one list of decisions to answer by number.

```
implement <Linear issue | Jira ticket URL | ticket ID | GitHub issue URL | freeform requirements>
  [in <repo-name>] [--worktree [--base <branch>]] [--skip-ui] [--no-validate] [--pr | --turbo]
```

## How it works

1. Read the ticket and investigate the target repo's conventions and existing patterns. Ask only what changes what gets built.
2. Pick the smallest design that meets the acceptance criteria.
3. Implement test-first, one behavior at a time: red, green, refactor. Commit once the changed files' tests pass.
4. Run a [code review](../code-review/) and then [validate](../validate/) on that commit, with no fixes in between. UI changes get a one-screenshot render check per page.
5. One fix pass: the safe review fixes, the bugs validate found (test-first), and the agent's own recommendation on every judgment call.
6. A review of only those fixes, and a quick re-check of the criteria and the fixed bugs.
7. One closing list: what changed, decisions made on your behalf, what needs you, and the alternative design not built.
8. For a Linear issue, branch from its `gitBranchName` and attach a PHI-free `agent-summary.md` as the point of record.

An implementer subagent writes the code and makes every later fix; review and validate run in separate agents so they aren't grading their own work. A list of tickets is worked one at a time.

## Options

| Flag | Effect |
|------|--------|
| `--worktree` | Work in a sibling git worktree, with its own local stack via the repo's `bin/worktree-setup` when present |
| `--base <branch>` | Stack on another branch. Stacked branches skip validate; validate the stack once with `validate --stack` |
| `--skip-ui` | Skip the browser render check |
| `--no-validate` | Skip QA |
| `--pr` | Open a draft PR at the end. Without it, nothing is pushed |
| `--turbo` | A quick local prototype: no questions, tests, review, or validate, one smoke check, and one `Prototype:` commit listing its assumptions and shortcuts. Never pushed. Run `implement` again without `--turbo` on that branch to harden it |

Full agent instructions: [`AGENTS.md`](AGENTS.md).
