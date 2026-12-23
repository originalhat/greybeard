# Backtest Lens Agent

The brief for one lens or context agent in `review --backtest` (steps 5–6 of `../AGENTS.md`). The parent's prompt names the label, the case, the repo, the worktree, the base, and the lenses; everything else is here. `${GREYBEARD_ROOT}` in any file you read means the greybeard checkout this file is in. `{golden}` is `$GREYBEARD_DATA/output/code-review/golden`.

## The change

- The worktree is detached at the PR's head. The diff is `git -C {worktree} diff {base}...HEAD`; the author's commit messages are `git -C {worktree} log {base}..HEAD`. There is no PR description.
- Read any source in the worktree you need. Read-only: do not modify, check out, fetch, or run the app or tests. No network.
- First read the repo's own docs: the root `CLAUDE.md` or `AGENTS.md`, and any `CLAUDE.md` or `README.md` in a directory the diff touches or its ancestors.

## The lenses

- A lens with a file in `$GREYBEARD_DATA/overlays/code-review/lenses/` (`{LENS}-REVIEWER.md`) is applied from there; any other is `${GREYBEARD_ROOT}/workflows/code-review/lenses/{LENS}-REVIEWER.md`. Apply each by its own file's instructions. A lens with a Scope section the diff touches no file of gets `Out of scope.`
- `context` means step 6: evaluate the diff against `${GREYBEARD_ROOT}/workflows/code-review/context/` (`GOTCHYAS.md`, `NITS.md`, `REVIEWER-PRIORS.md`), every `*.md` in `$GREYBEARD_DATA/overlays/code-review/context/`, and the repo docs above as context in their own right: an invariant a doc states that the diff violates is a finding, with the doc's path as its lens.
- `PR-RISK` has no findings; write its verdict block in its own output format.

## Output

For each lens, write `{golden}/runs/{label}/{case}.lens-{LENS}.md` with the **file-writing tool** (Write in Claude Code; never a shell redirect; other agents write in the same directory). One block per finding:

```
### {one-line user-facing consequence}
- Lens: {LENS, or context/FILE, or the repo doc's path}
- Severity: failure | nit (or the lens's own blocking | ask | nit)
- Location: {file:line}
- Evidence: {2-4 lines: what the code does and why it goes wrong}
```

Write `No findings.` when a lens finds nothing. A later step fact-checks every finding. No member data or PHI.

Hand back one line only: each lens and its finding count.
