# Greybeard

A multi-workflow system for code review, implementation, knowledge extraction, security testing, design analysis, refactoring campaigns, and on-call triage — powered by AI agents. Installable as a Claude Code plugin: install once, run from any project.

## Data Directory

Private data (cloned repos and workflow output) lives **outside the plugin** at `$GREYBEARD_DATA/`, which defaults to `~/.greybeard-data/`. Override it by setting `GREYBEARD_DATA` to point elsewhere (e.g. a shared volume). Keeping it outside the plugin cache protects proprietary source and accumulated output from being wiped on reinstall.

```
$GREYBEARD_DATA/
├── sources/                          # Cloned repositories
│   └── {repo}/
├── overlays/code-review/            # Private team lenses/ and context/ the review also runs; README.md says where they came from
├── overlays/checklists/            # Hand-off checklists per pause point (before-live, after-live); README.md says how agents use and grow them
├── overlays/trackers.md             # The team's Jira cloud and project key, Linear team and project IDs, labels
├── overlays/repos.md                # The team's repos: shorthand, GitHub slug, Datadog service, CircleCI project, on-call coverage
├── overlays/on-call/                # PHI.md (which systems may hold PHI), RUNBOOKS.md (domain folders, invariants, app-repo commands), ESCALATION-MAP.md
├── overlays/agents/                 # Private subagents; agents/sync-local.sh syncs them with the public ones
├── overlays/public-denylist.txt     # Patterns that must never appear in public greybeard; read by scripts/check-public.py
├── overlays/phi-patterns.txt        # Team ID formats and hosts scripts/phi-lint.py also flags, and spans it may ignore
├── overlays/{improve,implement,tidy}/context.md  # Per-repo notes those workflows read: linters, logins, CI quirks, shared containers
├── overlays/validate/context/{repo}.md  # Per-app launch, logins, seed data, known quirks for validate
├── overlays/saturation/{repo}.json  # Pinned limits for the saturation gauge, set and changed only by a person
└── output/                           # Workflow output
    ├── knowledge-extraction/{repo}/  # Domain records, language, questions
    ├── security-testing/{repo}/      # Scan results, security reports
    ├── design-audit/{repo}/          # Inventory, findings, design specs
    ├── campaigns/{repo}/{campaign}/  # Campaign strategy, inventory, plan, batch reviews
    ├── improve/{repo}/               # Improve knowledge base: state.json (visits, backlog), map.md, patterns.md, hotspots.tsv, slices/, runs/ (brief + record per run)
    ├── code-review/{repo}/fix-runs/  # review-fix audit records (one per run)
    ├── code-review/{repo}/runs/      # plain review run records (one per review, including review-fix rounds)
    ├── code-review/{repo}/calibration.md  # human review threads vs. run records, one entry per merged PR
    ├── code-review/golden/           # backtest: cases.json (approved golden set), candidates.md, BASELINE, runs/{label}/ (records, grades, RESULTS.md)
    ├── on-call/                      # Runbooks (per repo, by domain) and PHI-free audit logs
    ├── validate/{repo}/{run}/        # Validation runs: report, record, screenshots
    └── retro/                        # Retro state, reports, designs, backlog, changelog (default; override with $RETRO_HOME → a private repo)
```

### Public and private

Two repos, split by who may read them:

| Repo | Visibility | Holds |
|------|------------|-------|
| `greybeard` (this repo, `originalhat/greybeard`) | **Public** | Generic workflow machinery: pipelines, general lenses, templates, scripts, skills. Nothing that names a team's internals |
| `$GREYBEARD_DATA` (`originalhat/greybeard-data`) | **Private** | Everything learned about specific repos and teams: workflow output, private review overlays, runbooks, retro reports |

Before writing anything to this repo, ask whether it would be fine on a public GitHub page. Internal ticket text, quotes from internal threads, who owns what, a team's own review rules, tracker workspaces and IDs, customer or vendor specifics, and proprietary code all go in `$GREYBEARD_DATA` instead (team review rules in `overlays/code-review/`). A general lesson learned from private data can come here once it's rewritten without the specifics.

**No company or project specifics in this repo, ever.** That covers, in files and in commit messages:

- the company's name, its GitHub org, its repo names and their shorthands or nicknames
- ticket IDs, ticket keys, branch names that carry them, and tracker workspace names
- real PR numbers, incident stories, Rollbar or Datadog item IDs, dates tied to them
- people's names and handles, and who owns what
- vendor and partner names, and the team's own class, module, job, and component names
- team policy (which tool has a BAA, who approves what, deploy steps)

Public text names the role and reads the value from an overlay: repos, GitHub slugs, Datadog services and CircleCI projects from `$GREYBEARD_DATA/overlays/repos.md`, trackers from `overlays/trackers.md`, on-call specifics from `overlays/on-call/`, review rules from `overlays/code-review/`, private subagents from `overlays/agents/`. Examples use placeholders: repo `myapp`, GitHub `acme/myapp`, on-call ticket `OPS-1477`, Linear ticket `ENG-1234`, vendor `Acme` or "the vendor". A lesson from a real incident is written as "On one PR, …" with no repo, number, or class name; the story itself goes in `$GREYBEARD_DATA/output/`.

`scripts/check-public.py` enforces this. It matches staged lines (pre-commit) and commit messages (commit-msg) against the private denylist in `$GREYBEARD_DATA/overlays/public-denylist.txt`, and `--all` sweeps every tracked file. Turn the hooks on once per clone with `git config core.hooksPath hooks/git`. When it blocks a commit, rewrite the text or move it to `$GREYBEARD_DATA`. Never bypass it with `--no-verify`, and never weaken the denylist to get a commit through. When it misses something specific, add a pattern to the denylist and commit that in `$GREYBEARD_DATA`. Tests: `bash scripts/test/check_public_test.sh`.

`$GREYBEARD_DATA` is a git repo whose `origin` is the private `greybeard-data` repo. Its `.gitignore` tracks only `output/` and `overlays/`, and leaves out `sources/` (cloned proprietary code), screenshots and recordings, and validate's scratch files. Private doesn't relax the PHI/PII rule: everything committed there stays PHI-free.

Every workflow that writes there commits and pushes its own files when the run ends, with `bash ${CLAUDE_PLUGIN_ROOT}/scripts/commit-data.sh "<workflow>: <what>" <paths>`. It stages only the paths given (other runs may have uncommitted output, so never `git add -A`), commits straight to `main`, and pushes; history shows what changed and `git revert` undoes it. It never stashes, rebases, or force-pushes: if the push is rejected, or there is no `origin` or no repo, it says so and leaves things as they are. Relay that line to the user when it isn't a clean push. Tests: `bash scripts/test/commit_data_test.sh`.

Set up the data directory (one-time):
```bash
mkdir -p "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources" "${GREYBEARD_DATA:-$HOME/.greybeard-data}/output"/{knowledge-extraction,security-testing,design-audit,campaigns,improve,code-review,on-call,validate,retro}
```

This runs automatically on the first session after install (a `SessionStart` hook creates the dirs idempotently), so the manual `mkdir` is only needed if you want to populate `sources/` before launching Claude.

Clone repos to analyze into the data directory:
```bash
git clone <repo-url> "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/<repo-name>"
```

## Layout

```
greybeard/
├── .claude-plugin/plugin.json   # Plugin manifest
├── hooks/hooks.json             # SessionStart hook: creates $GREYBEARD_DATA dirs
├── hooks/sync-skills-if-changed.sh  # Stop hook (user settings): re-runs skills/sync-local.sh when a SKILL.md changed
├── scripts/commit-data.sh        # Commit a workflow's own files in $GREYBEARD_DATA by path and push (tests in scripts/test/)
├── scripts/check-public.py       # Blocks company/project specifics from this repo against the private denylist (tests in scripts/test/)
├── scripts/phi-lint.py           # Flags text that looks like PHI by file, line and rule, never the text; private patterns in $GREYBEARD_DATA/overlays/phi-patterns.txt (tests in scripts/test/)
├── hooks/git/                    # pre-commit and commit-msg hooks that run check-public.py (git config core.hooksPath hooks/git)
├── hooks/warn-unreviewed-push.sh    # PreToolUse hook (user settings): warns, never blocks, on a git push with no run record for HEAD or with open review findings (tests in hooks/test/)
├── hooks/deny-wide-find.sh          # PreToolUse hook (user settings): refuses a find that starts at / or ~ and points at the container or node_modules instead (tests in hooks/test/)
├── agents/                      # Custom subagents (canonical Claude Code frontmatter)
│   └── sync-local.sh            # Generates ~/.claude/agents + ~/.pi/agent/agents copies (+ $GREYBEARD_DATA/overlays/agents)
├── skills/                      # One skill per workflow — auto-activates on its trigger words
│   └── <workflow>/SKILL.md      # Thin router → workflows/<workflow>/AGENTS.md
├── workflows/                   # Shared instruction tree (lenses, pipelines, templates, context)
│   ├── code-review/             # Technical code review pipeline
│   │   ├── lenses/              # General technical criteria
│   │   ├── context/             # Team/repo-specific criteria (gotchas, nits, reviewer priors)
│   │   ├── scripts/             # last-reviewed-sha.sh: pre-push check; review-scope.sh: full, scoped, or no re-review; review-precision.py: kept findings acted on or not, per lens; open-findings.py: kept findings and nits on a branch nobody fixed or decided; golden.py: the backtest's cases, worktrees and scores (tests in scripts/test/)
│   │   └── templates/           # Report format, run record, calibration ledger
│   ├── review-fix/              # Loop-based auto-fix on top of code review
│   │   ├── pipeline/            # 3-phase triage → fix → gate loop
│   │   └── templates/           # Fix-run audit record format
│   ├── implement/               # Ticket/requirements → TDD → review then validate on one commit → one fix pass → scoped review → one decision list
│   ├── validate/                # QA: check the stated behavior, then explore around it (browser, API, or console)
│   │   ├── PERSONA.md           # Tester mindset, observation, user personas, oracles
│   │   ├── pipeline/            # Check → charter → explore loop → confirm
│   │   ├── lenses/              # Exploratory heuristics: where to look, what to try
│   │   ├── scripts/             # browser-run.sh: runs a browser script file in a bb browser-automation session
│   │   ├── context/             # Per-app launch, logins, seed data, known quirks
│   │   └── templates/           # Report and run record
│   ├── ask/                     # Cited answers from the domain knowledge index, falling back to code at origin/main
│   ├── knowledge-extraction/    # Business logic documentation pipeline
│   │   ├── pipeline/            # 5-phase extraction process
│   │   ├── scripts/             # domain-context.py: rules, open questions and terms for a set of files; knowledge.py: search over every rule, question, term and runbook through a generated index, and quality scores per repo with a recorded history; question-queue.py: the open questions to try next, which were tried, the broker queue, likely defects by severity, the answer runs' kill switch and scorecard; broker.sh: start, ask and stop the PHI-approved child that does PHI-bearing lookups (BROKER.md), printing only replies that pass phi-lint; ticket-harvest.py: the ticket harvest's provider gate and state; domain-load.py: how much change each domain took per month, breadth and crowding, the saturation gauge for one change, and proposed limits from a calm period (tests in scripts/test/)
│   │   └── templates/           # Output templates
│   ├── security-testing/        # Security vulnerability scanning
│   │   ├── pipeline/            # 3-phase scan process
│   │   ├── lenses/              # 17 security-focused lenses
│   │   └── templates/           # Output templates
│   ├── design-audit/            # Frontend design consistency assessment
│   │   ├── pipeline/            # 4-phase audit process
│   │   ├── lenses/              # Design dimension criteria
│   │   └── templates/           # Output templates
│   ├── campaign/                # Large-scale refactoring campaign execution
│   │   ├── context/             # Archetype-specific gotchas
│   │   └── pipeline/            # 6-phase plan → execute → review cycle
│   ├── improve/                 # N rounds on one branch: scout a slice → record knowledge → build the best backlog candidate; then validate, file defects, one PR
│   │   ├── pipeline/            # slice → scout → record → build per round, then finish
│   │   ├── scripts/             # pick-slice.sh (churn + review findings + APM hotspots, skips visited), map-hotspots.sh, scope-gate.sh (caps + denylist); tests in scripts/test/
│   │   └── templates/           # state.json schema, map, patterns, slice record, round brief, run record, Linear tickets
│   ├── on-call/                 # On-call ticket triage + self-improving runbooks
│   │   ├── pipeline/            # 5-phase triage → publish → capture → curate → sync
│   │   ├── context/             # Authoring standard (escalation map lives in $GREYBEARD_DATA/overlays/on-call/)
│   │   └── templates/           # Runbook, audit entry, and index templates
│   ├── tidy/                    # Clean up a finished track: worktree, stack, databases; harvest its threads and sweep its memory notes
│   │   └── scripts/             # track-memory.sh: the track's Claude Code memory notes and why each matched (tests in scripts/test/)
│   └── retro/                   # Retrospective over recent threads → quantified, ranked improvements
│       ├── KNOWLEDGE.md         # retro knowledge: the nightly hands-off retro over the knowledge flow
│       ├── scripts/             # knowledge-fence.py: what that mode may change, its commit gate, nightly cap and before/after compare (tests in scripts/test/)
│       ├── lenses/              # What is measured: one file per kind of friction (extend by adding a file); knowledge/ for retro knowledge
│       ├── pipeline/            # 5-phase gather → summarize → synthesize → report → apply
│       └── templates/           # Report, thread summary, state schema
├── sources/AGENTS.md            # Repo-relationship docs (edit in place)
└── sketches/                    # Drafts and ideas
```

Each skill is a thin entry point: its `description` carries the trigger words so Claude loads the right one, and its body points at `${CLAUDE_PLUGIN_ROOT}/workflows/<workflow>/AGENTS.md` for the full pipeline. The `workflows/` tree is the single canonical copy of every lens, template, and pipeline stage.

## Workflows — routing shorthand

The leading word routes the request to a workflow. Match on it directly.

| Say | Runs | Skill | Example |
|-----|------|-------|---------|
| `review` | Code Review | `gb-review` | `review https://github.com/acme/myapp/pull/8842` |
| `review --fix` | Code Review — Auto-Fix | `gb-review` (`--fix`) | `review --fix` (current branch) |
| `review --interactive` | Code Review — Interactive | `gb-review` (`--interactive`) | `review --interactive` |
| `review --calibrate` | Code Review — Calibrate | `gb-review` (`--calibrate`) | `review --calibrate https://github.com/acme/myapp/pull/980` |
| `review --backtest` | Code Review — Backtest | `gb-review` (`--backtest`) | `review --backtest --lens TRIGGER-COVERAGE` |
| `implement` | Implement | `implement` | `implement https://<your-org>.atlassian.net/browse/OPS-1477` |
| `implement --turbo` | Implement — Prototype | `implement` (`--turbo`) | `implement "show claim totals on the member page" in myapp --turbo` |
| `validate` | Validate | `validate` | `validate OPS-1477` |
| `validate --check-only` | Validate — Check Only | `validate` (`--check-only`) | `validate OPS-1477 --check-only` |
| `validate --breadth [N]` | Validate — Breadth | `validate` (`--breadth`) | `validate OPS-1477 --breadth`, `validate OPS-1477 --breadth 4` |
| `triage` | On-Call | `on-call` | `triage https://<your-org>.atlassian.net/browse/OPS-1477` |
| `extract knowledge from` | Knowledge Extraction | `knowledge-extraction` | `extract knowledge from myapp`, `harvest knowledge from thr_abc123`, `harvest knowledge from ticket OPS-1477`, `answer questions for myapp` |
| `ask` | Ask | `ask` | `ask how does myapp handle refunds`, `ask "…" in myapp --record`, `what do we know about …` |
| `pen test` | Security Testing | `security-testing` | `pen test myapp` |
| `design audit` | Design Audit | `design-audit` | `design audit myapp` |
| `campaign` | Campaign | `campaign` | `campaign plan "…" in myapp` |
| `improve` | Improve | `improve` | `improve --rounds 10 --pr`, `improve discover --slices 3`, `improve status` |
| `retro` | Retro | `retro` | `retro`, `retro --days 7`, `retro --ooo`, `retro walkthrough`, `retro rollback S-…` |
| `retro knowledge` | Retro — the knowledge flow only, hands off | `retro` | `retro knowledge`, `retro knowledge --report-only` |
| `tidy` | Tidy | `tidy` | `tidy`, `tidy ENG-2387`, `tidy --dry-run`, `tidy --ultra` |

`review` and `triage` are the two single-word entry points: **`review` always means code review** (of a GitHub PR or branch), and **`triage` always means on-call** (of a JIRA ticket). On-call's other phases keep the `on-call` prefix (`on-call publish/capture/curate/sync`); bare `triage` is the shorthand for starting one. `review --fix` and `review --interactive` stay under the `review` verb because they're the same evaluation with a loop bolted on, not a different concern.

### Code Review
Reviews code changes against technical lenses and team-specific context. `review <github PR URL>` or `review <branch-name> in <repo-name>`. Diffs against `origin/main`, reads the target repo's own `CLAUDE.md` docs, evaluates lenses + context, fact-checks findings and the PR description's premises, cross-repo analysis, reports an impact-first tally. The report opens with a saturation gauge from `knowledge-extraction/scripts/domain-load.py --change HEAD`: the last 30 days of change in the app and in each domain the diff touches, as bars against limits a person pinned in `$GREYBEARD_DATA/overlays/saturation/{repo}.json`, with a second mark at the usual pace, and whether this change crosses a limit. It is context, never a finding. Private team lenses and context that must not live in this public repo are plain files in `$GREYBEARD_DATA/overlays/code-review/`. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/code-review/AGENTS.md`.

### Code Review — Auto-Fix Mode
Runs the same lenses and context as `review`, but instead of stopping at a report, classifies findings, auto-applies the safe ones, commits them separately from the author's original commits, and re-reviews with a fresh pass — looping (bounded) until nothing auto-fixable remains or a 3-round cap is hit. A scope check (`code-review/scripts/review-scope.sh`) runs first: a branch already reviewed gets a review of only the commits since (`review --since <sha>`, 2-round cap) unless they are a large share of the branch or touch migrations or config; `--full` forces a full review. Never pushes; never runs against a branch you don't own. `review --fix` / `review --fix <branch-name> in <repo-name>`. Pipeline: `${CLAUDE_PLUGIN_ROOT}/workflows/review-fix/AGENTS.md`.

### Code Review — Interactive Mode
Runs the review, prints the report, then walks failures one by one — drafting a PR review comment in the user's voice (concise, question-framed, user-impact focused), revising on feedback, and posting inline to GitHub only after approval. Skips pre-existing findings; nits skipped by default. `review --interactive`; with `--approve-if-clean`, a review that asks nothing of the PR (no failures or nits, no data check, risk not `GET A REVIEWER`, head unchanged) approves it without asking, which is how pr-watch launches reviews. `--unattended` is for when the person is out of office (pr-watch `--ooo`): it posts the comments and submits one review that says Greybeard wrote it with no human review. It leans toward approving, requests changes only for blocking defects (behavior, data loss, security), and comments without approving when the diff reaches a sharp edge from the team's sharp-edges list or the risk check says `GET A REVIEWER`. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/code-review/AGENTS.md`.

### Code Review — Calibrate
After a PR with human review merges, compares every human review thread against the branch's run records and buckets it: caught, found late, misjudged, never raised, not a miss. Flags pushes that had no review between the last record and the push. Appends to `$GREYBEARD_DATA/output/code-review/{repo}/calibration.md` and prints proposals (a lens rule, a `REVIEWER-PRIORS` entry) when the ledger shows the same gap on two or more PRs. Never edits lenses itself. `review --calibrate <PR URL>`. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/code-review/AGENTS.md`.

### Code Review — Backtest
An offline eval of the review itself. Replays the pipeline on a golden set of past PRs whose bugs are known (calibration misses, reverts, fix commits, on-call tickets), each pinned at the commit a reviewer saw, with no PR description and nothing about the expected finding reaching the review. A Sonnet grader marks each case caught, demoted, dropped, or missed and names the lens that raised it; `scripts/golden.py score` compares the run with the accepted baseline in `golden/BASELINE` and lists regressions. Run it before changing a lens, context file, pipeline step, or model tier. `review --backtest [--label <label>] [--lens <LENS>] [--cases <id,…>] [--baseline <label>]`. Cases, runs and results live in `$GREYBEARD_DATA/output/code-review/golden/`. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/code-review/AGENTS.md`.

### Implement
Takes a ticket or a set of requirements and turns it into working, tested, reviewed, and validated code on a branch. An implementer subagent writes the code and makes every later fix, while review and validate run in agents separate from it; a list of tickets is worked one at a time, each with its own agents. Test-first (red then green, testing behavior not implementation); then a code review and then `validate` run on that commit, with no fixes in between; one fix pass applies the safe review fixes, fixes validate's bugs test-first, and takes the agent's own recommendation on judgment calls; a scoped `review --fix` covers only those fixes and `validate --check-only` re-checks. Asks mid-run only what changes what gets built; everything else lands in one closing list of decisions the human answers by number. `implement <Linear issue | Jira ticket URL | ticket ID | GitHub issue URL | freeform requirements>`, optionally `in <repo>`, `--worktree [--base <branch>]`, `--skip-ui`, `--no-validate`, `--pr`, `--turbo`. `--turbo` is a quick local prototype to try an idea: no questions, tests, review, or validate, one smoke check, one `Prototype: ` commit listing its assumptions and shortcuts, never pushed; re-running without `--turbo` on that branch hardens it. A stacked branch (`--base`) skips validate; the stack is validated once with `validate --stack`. Picks the smallest design that meets the criteria and reports the alternative as not built; render-checks UI changes with one screenshot per page. For a Linear issue, branches from its `gitBranchName` and attaches a PHI-free `agent-summary.md` to the issue as the point of record (what was built, why, the human's steers). Never pushes or opens a PR unless `--pr` is passed, which opens a draft whose title carries no ticket ID. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/implement/AGENTS.md`.

### Validate
General-purpose QA, done the way a creative human tester would do it. Checks each stated criterion as real use, then explores at and around the change: fresh sessions run charters drawn from a change map (entities, states, data paths, dependencies, never/always rules) and from lenses (inputs, counts and position, CRUD, states, timing, following the data, the ecosystem, roles, navigation, small screens). A debrief after each round follows up on bugs and leads; it stops when the backlog is empty, a round finds nothing new, or the round cap hits. Every finding is replayed before it is reported. Uses a browser for UI changes, and HTTP or a local console for APIs, jobs, and model rules. `validate <ticket | PR URL | branch in repo | freeform>`, optionally `--check-only`, `--rounds N`, `--url <base-url>`; `validate --stack <top-branch> in <repo>` validates a stack of branches once and tags each bug with the branch that introduced it. `--breadth [N]` is for epics and large features: the parent maps the change once, splits it into areas, up to N or as many as it judges the change needs (up to 6) when N is left off (an end-to-end user journey first, else a ticket, a surface, or a risk across them), runs each area's check and explore loop in its own child bb thread against the one local app instance the parent launched (separate browser sessions and logins, never a second copy) with the whole change in it, gives every seam between parts an owner, then runs the charters that need app-wide state one at a time and an integration round where two areas meet, de-duplicates, and writes one report. `implement` runs it itself for branches built on `main`. Never touches production, never modifies code, never commits to the repo under test. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/validate/AGENTS.md`.

### Knowledge Extraction
Extracts business logic from code into structured documentation. `extract knowledge from <repo>` / `catch up knowledge for <repo>`. 5-phase pipeline → domain records, ubiquitous language, open questions. `harvest knowledge from <thread id>…` takes what a bb thread settled that the code can't show (answered open questions, reasons behind rules, corrections, terms) into those records and commits it; `tidy` runs it for every track. `harvest knowledge from ticket <key or URL> [--unattended]` does the same from a closed on-call ticket and the changes that name it (`TICKET-HARVEST.md`): PHI-approved provider only, domain records only, no writes to any tracker or chat, and a last line of `Ticket harvest: <KEY> done` or `failed: <reason>`. `answer questions for <repo>… [--limit N] [--scorecard]` works down the open questions unattended and in series, 5 per repo by default: code and history, then the tracker and on-call tickets, then production data, then everything else connected. Lookups that may hold PHI go through one Bedrock broker child (`BROKER.md`, `scripts/broker.sh`); while Bedrock is signed out their requests wait in `broker-queue/`, and the next signed-in run works that queue first. It closes only what it can cite as `answered (agent, unreviewed)`, never closes a Critical, legal, compliance, security or finance question, and parks the rest, those for a person in `questions-for-people.md`. A likely defect it finds is never filed; it is tagged `critical`, `high`, `medium` or `low` by its impact on people, and a `critical` one sends a push notification. `scripts/question-queue.py` picks by priority, skips those tried lately or parked, and holds the kill switch: too many verdicts demoted in the check, or a `phi-lint` hit in what a run wrote, pauses all answer runs. Other workflows read the knowledge through `scripts/domain-context.py <repo> <files>`, which prints only the rules, open questions and terms for those files, flags rules whose anchored symbol is gone, and counts commits since extraction: the review `DOMAIN-KNOWLEDGE` lens, improve's slice scouting, implement's investigation (open questions it touches go in the closing list), and validate's change map (recorded rules become Never and Always oracles; watch-outs and open questions become charters). Details: `${CLAUDE_PLUGIN_ROOT}/workflows/knowledge-extraction/AGENTS.md`.

### Ask
Answers a question about how the apps work from the recorded domain knowledge, searched through `knowledge-extraction/scripts/knowledge.py`. `ask <question> [in <repo>]`, "what do we know about…", "how does <app> handle…". Short answer first, every claim cited by ID and `path:line` with the rule's confidence, then the open questions that bear on it and whether cited files changed since extraction; when the records don't settle it, it reads the code at `origin/main` and says so. Read-only; `--record` adds an unanswered question to the repo's `open-questions.md` and commits it. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/ask/AGENTS.md`.

### Security Testing
Scans entire repositories for security vulnerabilities against 17 focused lenses. `pen test <repo>` / `catch up security for <repo>`. Prioritized Critical/High/Medium/Low report; incremental catch-up via `.scan-state.json`. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/security-testing/AGENTS.md`.

### Design Audit
Scans frontend repositories for design consistency and produces a living design specification. `design audit <repo>` / `catch up design for <repo>`. The `design-spec.md` output feeds the code-review `DESIGN-CONSISTENCY-REVIEWER` lens. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/design-audit/AGENTS.md`.

### Campaign
Executes large-scale, systematic refactoring campaigns across many files over multiple sessions. `campaign plan <goal> in <repo>`, `campaign continue <campaign> in <repo>`, `campaign status <campaign> in <repo>`. Details (execution modes, DDD integration): `${CLAUDE_PLUGIN_ROOT}/workflows/campaign/AGENTS.md`.

### Improve
Continuous small improvements to an existing codebase. A run is `--rounds N` (default 1), or `--loc N` rounds until the branch reaches N changed lines (20-round cap), on one `improve/<date>-batch` branch, each round in its own subagent while the parent checks every round and steers the next through a shared brief. Preflight pulls production hotspots from Datadog APM (`scripts/map-hotspots.sh` maps the slowest endpoints and jobs by total time to their files). A round scouts one slice of 2-3 related files (`scripts/pick-slice.sh`: most-changed, most review-flagged, and hottest in production first, unchanged visited files skipped) with the code-review lenses applied to existing code, records the results in a per-repo knowledge base (`map.md` conventions, `patterns.md` recurring observations, a `state.json` backlog), and builds the best backlog candidate through `implement` as its own commits, reviewed with `review --since <round base>` and checked by `scripts/scope-gate.sh` (8 files, 250 lines, no migrations, dependencies, CI, routes, or auth paths). The finish catches up with main, runs one `validate` of the combined behavior changes, fixes what the branch broke, files the defects found along the way in the Linear Improvement defects project ("Needs validation first" when unconfirmed), and with `--pr` opens one draft PR. A pattern seen in 3 slices becomes a cross-cutting candidate; work too big for a round becomes a proposed `tech debt` ticket, filed only when the human approves it, recommending one PR, or a campaign only past a high bar (behavior or contract changes at many sites, data, migrations), never started by improve itself. Performance candidates ship with a test that counts the work (queries, requests, renders) before and after, and `improve status` compares production p95 after merge; `--focus perf` runs only on hotspots. Behavior-preserving changes by default; a small behavior change with a big structural payoff is built but flagged, with before/after screenshots. `improve [in <repo>] [--rounds N] [--loc N] [--focus <path> | perf] [--worktree] [--pr] [--no-validate] [--no-file]`, `improve discover [--slices N]`, `improve I-<n> …`, `improve status`, `improve reject I-<n> "<why>"`. Never stacks PRs, never merges. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/improve/AGENTS.md`.

### On-Call
Triages engineering on-call tickets and turns every resolution into durable knowledge — runbooks plus a PHI-free audit trail. Spans the on-call repos listed in `$GREYBEARD_DATA/overlays/repos.md`. `triage <Jira ticket URL>` / `triage OPS-1477`. Five verbs: `triage`, `on-call publish`, `on-call capture`, `on-call curate`, `on-call sync`. Runbooks/audit logs are the source of truth in `$GREYBEARD_DATA/output/on-call/` (PHI/PII-free). Needs the `atlassian` (JIRA) MCP — declared in the plugin's `.mcp.json`. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/on-call/AGENTS.md`.

### Retro
A retrospective over recent bb threads, synthesized in two independent subagents. The inefficiency track quantifies recurring friction (corrections, steers, failed commands, minutes lost) and proposes the most deterministic fix for each pattern — config and tooling first, structure, skill mechanics, memory, prose rules last — with its before and after impact, placed on a value by confidence 2x2. The feedback-loop track proposes at most three opportunities per run: a miss (work that came out wrong and was caught late, by the user, or not at all) and the loop that would catch the next one (signal, sensor, where it feeds back, cadence, first step); approving one writes a design note and a line in the retro backlog (a ticket only when asked), never builds it. High-confidence fixes that are local and reversible are applied during the run and reported with a rollback; the rest are walked one at a time for approval. `retro --ooo` (out of office) never asks: it applies what passes a stricter bar (no guardrail loosened, one change per file), leaves the rest, and the next walkthrough opens with what changed while the user was away. `retro` (since last run), `retro --days 7`, `retro --report-only`, `retro --ooo`, `retro walkthrough`, `retro apply S-…`, `retro reject S-…`, `retro rollback S-…`, `retro status`. State, reports, designs, the backlog, and changelog live in `$RETRO_HOME` (default `$GREYBEARD_DATA/output/retro/`; point it at a private repo). `retro knowledge` is the nightly, hands-off mode over the knowledge flow only (extraction, answer runs, broker, index, `ask`), started in its own thread by the nightly answer run as its last step: it waits for running `[knowledge]` threads, judges changes a week old and rolls back the worse ones, then applies at most 2 small changes a night, itself included, each inside a fence and a pre-commit gate that are a script (`retro/scripts/knowledge-fence.py`) it may not edit; safety gates, the broker's reach and budgets stay frozen, public commits are never pushed, and the rest is listed for a person. It keeps its own files in `$RETRO_HOME/knowledge/`, and the daily retro queues knowledge-flow suggestions there instead of applying them. Its own threads carry `[retro]`. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/retro/AGENTS.md`.

### Tidy
Cleans up what an implementation track left on this machine once it's merged or abandoned: the worktree and local branch, its Docker containers, images, volumes and per-worktree databases, dev servers, and stray screenshots. Gitignored notes are copied into the main checkout first, and domain knowledge from the track's threads is harvested into the knowledge-extraction records. Its Claude Code memory notes are swept too: ticket progress is deleted, repo gotchas go out as a draft agent-docs PR (stacked on the track's PR while it's open, otherwise on `main`), and domain facts, team policy and workflow lessons go where they belong. A safety gate keeps anything unrecoverable or still in use: a dirty worktree, a branch whose content isn't on `origin` (squash-aware), or an image another worktree still runs. It never stashes or resets, and never deletes remote branches. `tidy [<ticket | branch | worktree path>] [in <repo>] [--dry-run] [--keep-branch] [--keep-data]`. `tidy --ultra [--dry-run] [--yes]` does the same for every track on the machine: anything a live thread uses (bb environment, recent git activity, running container or process) is kept, it asks once before removing, and it ends by restarting the shared Postgres and Redis and fast-forwarding clean main checkouts. Details: `${CLAUDE_PLUGIN_ROOT}/workflows/tidy/AGENTS.md`.

## Sources

Clone repositories to analyze into the data directory (see above). See `sources/AGENTS.md` for repo-relationship documentation. When comparing against other repos, always use their `main` branch and pull latest.

## Adding New Workflows

See `${CLAUDE_PLUGIN_ROOT}/workflows/AGENTS.md` for conventions on creating new workflows and their matching skill entry points.
