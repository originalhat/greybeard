---
name: validate
description: >-
  QA a change against running software the way a creative human tester would:
  check it does what it claims, then explore around it for what nobody
  specified. Use when the user says "validate <ticket>", "validate this
  branch", "qa this", "QA this PR", "check acceptance criteria", "browser test
  this", "exploratory test", "bug bash", "try to break this", "poke at it", or
  "find edge cases". Takes a Jira ticket, GitHub issue or PR URL, a branch `in
  <repo>`, or freeform requirements. Browser for UIs, HTTP or a local console
  for APIs, jobs and model rules; replays every finding and ranks bugs by user
  impact. `--check-only` skips exploration; `--rounds N` (default 4); `--url
  <base-url>` for a non-production environment; `--stack <top-branch>`
  validates a stack once and tags each bug with its branch; `--breadth [N]`
  ("validate this epic") splits a large change into areas, each in its own
  bb thread. Never touches production, modifies code, or commits.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# Validate

A ticket, PR, or branch in; running software used like a curious human
tester would use it; a report of what works, what users will trip on, and
how hard we looked out.

**Trigger:** `validate <Jira ticket URL | ticket ID | GitHub issue URL | GitHub PR URL | freeform requirements>`, or `validate <branch-name> in <repo-name>`, or `validate --stack <top-branch> in <repo-name>`. Optional `--check-only`, `--rounds N`, `--url <base-url>`, `--breadth [N]`.

**Run:** execute `${CLAUDE_PLUGIN_ROOT}/workflows/validate/AGENTS.md`.

That file holds the full pipeline: intake, pick the interfaces (browser, HTTP,
console), launch, change map, check
(`pipeline/01-acceptance-check.md`), then charter, the explore loop, and
confirm (`pipeline/02-exploratory.md`), `--breadth` areas
(`pipeline/03-breadth.md`), and the report per
`${CLAUDE_PLUGIN_ROOT}/workflows/validate/templates/VALIDATION-REPORT.md`.
Every agent gets `${CLAUDE_PLUGIN_ROOT}/workflows/validate/PERSONA.md` and
the lenses its charters name from
`${CLAUDE_PLUGIN_ROOT}/workflows/validate/lenses/`.

Target repos live under `$GREYBEARD_DATA/sources/{repo}/` (default
`~/.greybeard-data/`). Drives the browser with `bb browser-automation` (`${CLAUDE_PLUGIN_ROOT}/workflows/validate/BROWSER.md`) for UI changes, and needs the GitHub
MCP for PRs and the `atlassian` MCP for Jira tickets.

`implement` runs it itself for a branch built on `main`. Run it by hand for
a stack (`--stack`, once its last branch is built), for a branch built some
other way, or after `implement --no-validate`.
