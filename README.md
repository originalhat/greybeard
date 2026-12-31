# Greybeard

A senior engineer's habits, packaged as AI agent workflows. Installable as a [Claude Code](https://github.com/anthropics/claude-code) plugin: install once, run from any project.

## Why

Agents write code fast. What still takes a seasoned engineer is everything around the code: reading a diff against what the team has learned the hard way, trying to break a change before users do, knowing *why* the code is the way it is, cleaning up as you go, and learning from every incident.

Greybeard turns each of those habits into a repeatable workflow, built from focused lenses, staged pipelines, and templates. And it remembers. Domain knowledge, runbooks, review calibration, and an improvement backlog accumulate in a local data directory, so every run starts from what the last one learned.

- **Evidence over opinion.** Review findings are fact-checked against the code, QA bugs are replayed before they are reported, and root causes are confirmed with read-only queries before a fix is proposed.
- **Humans decide.** Nothing is pushed, merged, or posted without you asking. Questions are batched into one list you answer by number.
- **Knowledge compounds.** Output lives in `$GREYBEARD_DATA`, a git repo of its own, so you can see what changed and revert it.
- **Safe by default.** Read-only against production, and PHI/PII-free by design.

## Workflows

| Workflow | What it does for you | Try it |
|----------|----------------------|--------|
| [Implement](workflows/implement/) | Ticket or requirements in; a test-first, reviewed, QA'd branch out, with one list of decisions at the end | `implement ENG-123` |
| [Code Review](workflows/code-review/) | Reviews a PR or branch against 42 technical lenses plus your team's own context, fact-checks every finding, and reports impact first. Can auto-fix, walk you through comments, and measure itself against human reviewers | `review <PR URL>` |
| [Validate](workflows/validate/) | QA like a curious human tester: checks the change does what it claims, then explores around it for what nobody specified | `validate <PR URL>` |
| [Improve](workflows/improve/) | Rounds of small, reviewed improvements to an existing codebase, guided by churn, past review findings, and production hotspots | `improve --rounds 5 --pr` |
| [Campaign](workflows/campaign/) | Large refactors and migrations across many files and sessions, in reviewable batches | `campaign plan "convert JS to TypeScript" in my-repo` |
| [Knowledge Extraction](workflows/knowledge-extraction/) | Turns code into living documentation of business rules, domain language, and open questions, which the other workflows then use. Works down the open questions unattended | `extract knowledge from my-repo`, `answer questions for my-repo` |
| [Ask](workflows/ask/) | Answers a question about how your apps work from the recorded knowledge, with a citation for every claim | `ask how does my-repo handle refunds` |
| [Security Testing](workflows/security-testing/) | Whole-repo scan against 17 security lenses, ranked Critical to Low | `pen test my-repo` |
| [Design Audit](workflows/design-audit/) | Inventories a frontend's visual tokens and patterns and writes a living design spec | `design audit my-repo` |
| [On-Call](workflows/on-call/) | Triages on-call tickets and turns every resolution into a runbook and a PHI-free audit trail | `triage OPS-1477` |
| [Retro](workflows/retro/) | Reads recent agent threads, quantifies where you had to correct or wait, and fixes the workflows themselves | `retro` |
| [Tidy](workflows/tidy/) | Cleans up worktrees, branches, containers, and databases once a track is merged | `tidy` |

## How they fit together

```
            knowledge extraction ──── domain rules, terms, open questions ────┐
                                                                              ▼
 ticket ──▶ implement ──▶ review (--fix) ──▶ validate ──▶ PR ──▶ merge ──▶ tidy
               ▲              ▲                                     │
               │              └── calibrate / backtest ◀────────────┘
          improve / campaign
                                    retro ──▶ improves every workflow above
```

`implement` runs `review` and `validate` on its own work. `improve` and `campaign` build through `implement`. Review calibration and backtests measure the review against what humans caught after merge. `retro` closes the loop on how the agent itself is working.

## Install

This repo is its own marketplace (`.claude-plugin/marketplace.json`):

```
/plugin marketplace add casconed/greybeard
/plugin install greybeard@greybeard
```

For a local clone you're developing against, add it by path instead:

```
/plugin marketplace add /path/to/greybeard
/plugin install greybeard@greybeard
```

### Other agents (Codex, Pi, bb)

The workflows work with any agent that reads `SKILL.md` files. Clone this repo and run:

```bash
bash skills/sync-local.sh
```

That writes each skill, with this checkout's path filled in, to `~/.bb/skills`. bb hands those to every agent it runs and offers each one as a slash command (`/implement`), whichever model the thread uses. Outside bb, point your agent's skills setting at that folder, or pass `--claude` to also write `~/.claude/skills` for the claude CLI without the plugin. Inside bb, don't: bb lists a skill only once, and a second copy outside its folder can hide the slash command from other models. Re-run it after pulling. [`workflows/RUNTIME.md`](workflows/RUNTIME.md) explains how model tiers, subagents and tool names map onto your agent.

Clone the repos you want to work on into the data directory:

```bash
git clone https://github.com/your-org/your-repo.git "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/your-repo"
```

Then ask your agent to run a workflow. The leading word (`review`, `implement`, `validate`, `triage`, …) routes the request.

## Data directory

Cloned repos and workflow output live outside the plugin at `$GREYBEARD_DATA/` (default `~/.greybeard-data/`), so reinstalling never wipes proprietary source or accumulated knowledge. It is created on the first session after install. Make it a git repo with a private remote to back it up and keep its history; this repo stays public and generic, and everything specific to your team lives there. The full layout and the public/private split are in [`CLAUDE.md`](CLAUDE.md#data-directory).

Team-specific review rules that shouldn't live in a public repo go in `$GREYBEARD_DATA/overlays/code-review/`. See [Code Review](workflows/code-review/#make-it-yours).

## Repository layout

```
greybeard/
├── .claude-plugin/   # Plugin and marketplace manifests
├── skills/           # One thin entry point per workflow, carrying its trigger words
├── workflows/        # Each workflow's README, agent instructions, lenses, pipeline, templates
├── agents/           # Custom subagents
├── hooks/            # Session and push hooks
├── scripts/          # Shared helpers, such as committing output to the data repo
└── sources/          # Notes on how the target repos relate
```

## Adding a workflow

New workflows go in `workflows/<name>/` with a `README.md`, an `AGENTS.md`, and a matching `skills/<name>/SKILL.md`. See [`workflows/AGENTS.md`](workflows/AGENTS.md) for conventions.

## License

MIT
