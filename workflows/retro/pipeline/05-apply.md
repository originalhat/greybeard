# Phase 5: Apply

High-confidence suggestions are applied during the run, optimistically, and reported; the user reviews them afterwards and rolls back what they do not want. Low-confidence suggestions are applied only on the user's word, through `retro walkthrough`, `retro apply <ids>`, `retro reject <ids> [reason]`, or a reply in the run's own thread.

## Auto-apply

Runs in a `retro` run right after synthesis (phase 3) and before the report (phase 4), so the report states what already changed. `--report-only` skips it. It covers both high-confidence quadrants, high value first, then low value. Feedback-loop opportunities (`O-…`) are never auto-applied.

A suggestion is auto-applied only when all of these hold; otherwise it goes to the walkthrough, and the report says which rule sent it there:

- Confidence is `high` (`03a-inefficiencies.md` step 6), and effort is `small` or `medium`. `large` gets a design note and a backlog line, never an edit.
- The change is local and has a one-step rollback: a path-scoped commit in a git repo, or, for a file outside git, a backup copy under `$RETRO_HOME/backups/{id}/` with a restore command.
- It does nothing outward-facing: no push to any repo but `RETRO_HOME`, no PR, ticket, comment, or message to a person, nothing against staging or production, no credential rotation, no deleted data.
- The proposed change carries no open choice for the user ("say if it should be narrower" means it is not ready to apply).
- Its target is not in the knowledge flow (`../AGENTS.md`, Two retros). Those are queued for `retro knowledge`, here and in the walkthrough.
- It does not revisit a `rejected` or `rolled-back` suggestion, and its target files have no uncommitted work from another thread.

For each one:

1. Apply exactly the proposed change.
2. Run its **How we'll know** check. If the check fails, undo the change, and send the suggestion to the walkthrough with what the check printed.
3. Commit it, one path-scoped commit per suggestion, message `{id}: {short summary}` (skill or workflow changes follow the repo rules under Applying below). Push only `RETRO_HOME`.
4. Record it: `status: accepted`, `autoApplied: true`, `resolvedAt`, `commits`, `rollback` (the exact command), and the check's result in `reason`. Add a changelog line marked `auto`.

When the sandbox or the permission classifier refuses a write, do not route around it. Leave the change unapplied, set `status: handed-off`, write the exact commands for the user into the report and the final message, and let phase 1 of the next run check whether it landed.

## Out of office

`retro --ooo` is for when the user is away. Starting it is their standing OK to run to the end without asking. Nobody reads the run until they're back, so it does not ask, park on a card, or wait for a reply, and it makes every call the walkthrough would otherwise ask about. The scheduled automation takes it as `[retro] /retro --ooo` while the user is out. `--ooo` cannot be combined with `--report-only`.

It runs auto-apply as above with every gate unchanged, plus these, because no one will check a change until days later:

- **Pick the open choice.** When the only thing stopping a high-confidence suggestion is an open choice in its change, take the recommended option, apply it, and record the pick in `reason` (`ooo: took {option}`). If the suggestion names no recommendation, leave it for the user.
- **Nothing that loosens a guardrail.** Leave for the user any change that widens permissions or the sandbox, removes a confirmation or approval step, weakens a denylist, PHI check, or review gate, or changes what may run against staging or production. A change that tightens one of these may be applied.
- **One change per target.** Leave a suggestion for the user if its target file already has an unreviewed out-of-office change (`ooo: true`, `accepted`, and `resolvedAt` after `lastWalkthroughAt`, or any time when that is null). Unreviewed changes should not pile up on one file.
- **At most three a run.** Apply in quadrant order and leave the rest for the user, with `oooReason: "over the run cap"`.

Everything else waits until the user is back, and stays `proposed` with an `oooReason` that names the rule: low confidence, large effort, an open choice with no recommendation, a guardrail, a target that already has a change, the cap, anything outward-facing, and every feedback-loop opportunity (no design note is written, since approving one is the user's call). A `handed-off` item stays handed off. Set `ooo: true` on every suggestion and opportunity this run decides, applied or not.

The run ends on the report (`04-report.md` § Final message, out-of-office variant). It does not open a walkthrough.

### Back from out of office

The first `retro walkthrough` (or plain `retro`) after an out-of-office stretch starts with **While you were out**: one line per suggestion with `ooo: true`, `status: accepted`, and `resolvedAt` after `lastWalkthroughAt`. Each line gives the id, what changed in one sentence, and its rollback command. After that list, the walkthrough runs as usual over everything still `proposed`, including what was left for the user. When the walkthrough ends, set `lastWalkthroughAt` to now.

## Rollback

`retro rollback <ids>` undoes auto-applied or approved suggestions. Run each recorded `rollback` step (a `git revert` of the recorded commit, or restoring the backup), confirm the target matches its state before the change, and push `RETRO_HOME` if it changed. Record `status: rolled-back`, `resolvedAt`, and the user's reason if they gave one; a rolled-back suggestion is never re-applied automatically and is re-proposed only with new evidence and the rollback reason addressed. Changelog line: `- **{id}** rolled back: {reason}.`

## Walkthrough

The walkthrough covers what auto-apply did not: the low-confidence quadrants, high-confidence suggestions sent back by a rule above, and `handed-off` items still waiting on the user. Present open suggestions **one at a time**, in quadrant order (high value · high confidence, high value · low confidence, low value · high confidence, low value · low confidence), then id order within a quadrant, overlapping ones together, then open opportunities in id order. Each one is its **card** from `templates/SUGGESTION.md` or `templates/OPPORTUNITY.md`: the header line, the two-to-four-sentence paragraph, and then one line:

`{n} of {open}. Approve, skip, change, or "details" for the evidence, exact change, and rollback.`

Nothing else. When the user says `details`, print that suggestion's **Details** block from the report (magnitude, before/after, how we'll know, evidence, change, rollback, before you decide) and ask again. When the change needs the user's hands (a `handed off` item), the command block follows the card.

Then stop and wait. Accept partial approvals ("2 to 4 but not 1"), edits ("drop the last line", "production only"), and "not sure yet" (record `deferred`). Apply immediately on approval, record, commit, and present the next card in the same message.

## Applying

- Apply exactly what was approved, with the user's edits. Do not widen.
- **Before touching a repo**: `git -C <repo> status --short`. If files you need already carry uncommitted work from another thread, do not mix. Stage only your hunk against `HEAD` (`git show HEAD:<file>` + your edit + `git hash-object -w` + `git update-index --cacheinfo`), or, if your change depends on the uncommitted work, stop and ask whether to commit that work as its own item first. Never `git add -A`. Never switch branches in a shared checkout.
- **Skill or workflow changes** go in this repo, one commit per suggestion, following its convention. If the change adds a verb, flag, or output path, update the skill's `SKILL.md`, `workflows/AGENTS.md`, the root `CLAUDE.md` data-directory tree, and the workflow's `README.md` in the same commit (the root `README.md` only when a workflow is added or its one-line pitch changes), then run `skills/sync-local.sh`.
- **Config changes** to the user's settings may be refused by the permission classifier. Hand the user the exact change, mark the suggestion `handed-off`, and let phase 1 of the next run verify it landed; the user can also confirm in the thread.
- **Opportunities** (`O-…`): approval means design it, not build it. Write `$RETRO_HOME/designs/{id}-{slug}.md` from the Details block (the miss, today, the loop, payoff, first step, evidence), set `status: accepted` and `designNote`, then ask in one line whether to track it in the backlog or open a ticket. The backlog is the default: add a line under **Open** in `$RETRO_HOME/BACKLOG.md` (id, title, approval date, design link, first step) and record `ticket: "BACKLOG.md"`. Open a Linear or Jira ticket only when the user asks for one, and record its id in `ticket`. Building the loop is a follow-up for `implement` or a spike, started by the user. No rollback; `retro reject O-…` after acceptance just closes it.
- **Large suggestions**: write `$RETRO_HOME/designs/{id}-{slug}.md`, then track it the same way as an opportunity: a line in `$RETRO_HOME/BACKLOG.md` by default, or a ticket (Linear or Jira MCP) when the user asks for one, linked from the design note, state, and changelog. Status `accepted`; the backlog line or the ticket tracks the work.
- **Sandbox-derived claims** about tool state (a token "invalid", a socket "denied") are re-checked outside the sandbox before being reported as broken.

## Recording

In `state.json`: `status` → `accepted` | `handed-off` | `rejected` | `deferred` | `rolled-back`, `autoApplied` (true only for auto-apply), `rollback`, `resolvedAt`, `reason` (what was applied, how it deviated from the proposal, or why it was skipped; for rejections keep the user's reason so the pattern is not re-proposed), `commits` (repo → sha), `ticket` if any.

In `$RETRO_HOME/CHANGELOG.md`, newest first under today's date: `- **{id}** {target}: {what changed in one line}. {Deviation from proposal, if any}. {Repo and sha, pushed or not}.`

## Commits

- `RETRO_HOME` repo: one path-scoped commit per suggestion, message `{id}: {short summary}`, then push if a remote exists.
- Other repos: one commit per suggestion, path-scoped, on that repo's usual branch convention. **Never push another repo** unless the user says to. When a repo has unpushed retro commits at the end of a walkthrough, list them.

## Closing a walkthrough

When nothing is `proposed`: list what changed by repo with shas, the design notes and tickets written for opportunities, what was skipped and why, what is deferred, and any unpushed repos. If the walkthrough surfaced a correction to this workflow itself (a misread pattern, a missing check), fix `workflows/retro/` in the same session and say so.
