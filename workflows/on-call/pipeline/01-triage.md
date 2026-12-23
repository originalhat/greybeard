# Phase 1 — Triage

You are helping an on-call engineer triage and solve an engineering request ticket. This phase is **read-only against production** — it produces an analysis and a proposed fix, it does not write to JIRA or run any mutation.

## Input

An on-call ticket ID (e.g. `OPS-1477`), or a free-text problem description. Optionally a target repo, one of the on-call repos in `$GREYBEARD_DATA/overlays/repos.md`; if unspecified, infer it from the ticket, defaulting to the primary one.

`--unattended` means a watcher started this thread and nobody reads it until the turn ends. Don't stop to ask anything: work all the way to a proposal, and put what you'd have asked in the closing list (see Next). It needs a console runner (below); without one, do everything up to the first snippet and end there.

**Console runner.** `$GREYBEARD_DATA/overlays/consoles.md`, when it exists, names a command that runs a read-only snippet against an app's production console and prints only its `OUT ` lines, a preview mode for fix scripts, a write command that runs only with the engineer's approval, and ticket commands that print a ticket (with its attachments), search tickets, post a comment and mark a ticket done. Read it before Phase 1d. With a runner for the ticket's app you run the read-only snippets yourself; without one the engineer runs them.

Fetch JIRA tickets with `mcp__atlassian__getJiraIssue` using the Jira cloud from `$GREYBEARD_DATA/overlays/trackers.md` as `cloudId`, `responseContentFormat: "adf"`, and `"fields": ["attachment", "comment"]`. The on-call project key is in the same file (`OPS` in the examples here). Use ADF format to avoid inline image errors. If the fetch fails or the connector isn't available, use the ticket commands from `consoles.md` when there are any; otherwise, or if the input already contains a description, proceed with what's available.

For relevant attachments (CSVs, spreadsheets, logs), download with:

```bash
curl -s -L -u "$ATLASSIAN_EMAIL:$ATLASSIAN_API_TOKEN" "<attachment_content_url>" -o /tmp/<filename>
```

**Prior analysis.** A previous run may have attached its analysis to the ticket as `<TICKET-ID>.md` (via `publish`). If the ticket's attachment list contains such a file, download and read it **first** — it is the cross-engineer source of truth. Also check `audit/{YYYY}/{MM}/<TICKET-ID>.md` in the data dir for a prior PHI-free audit entry.

**Intake rules.** `$GREYBEARD_DATA/overlays/intake.md`, when it exists, says which requests belong in the on-call queue and where the rest go: the buckets, the destination for each redirect, calibration tickets and the tone of a redirect comment. Read it before Phase 0. Without it, skip Phase 0 and triage every ticket.

## Steps

### Phase 0 — Fit check

Fetch the ticket and read any prior analysis first. Then decide whether the ticket belongs in on-call at all, before any repo pull, code search or snippet.

- **Sort it into one bucket** from `intake.md`. Judge by what the ticket asks for, not how it is worded.
- **A named failure is always triaged.** If the ticket names a specific thing that was supposed to happen and didn't (a record that never arrived, an action that errored, a payment that didn't go out), triage it, even when it is phrased as a check-in or a question.
- **When unsure, triage.** A redirect needs a clear fit. A mixed ticket (a real failure plus a feature ask) is triaged for the failure, and the closing comment redirects the rest of the ask.
- **Fits on-call:** go on to Phase 1a. If it meets a top-priority criterion in `intake.md`, say so on the first line of the analysis.
- **Doesn't fit:** stop here. No code search and no snippets, unless `intake.md` allows a quick answer for that bucket, and then only within the limits it sets. Output the redirect (see Next).

### Phase 1a — Gather context (parallelize)

Run in parallel — they are independent:
- **Fetch the ticket** from JIRA, if Phase 0 didn't.
- **Pull latest** on the target repo clone: `git -C "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/{repo}" fetch origin && git -C "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/{repo}" checkout main && git -C "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/{repo}" pull`.
- **Read the runbook INDEX** at `$GREYBEARD_DATA/output/on-call/runbooks/{repo}/INDEX.md`.

### Phase 1b — Classify and match

Identify the **ticket type** — this sets investigation depth:
- **Ops data change** (update end dates, re-enroll member, extend plan) — look for a runbook match, generate a console script, minimal codebase exploration.
- **Data investigation** (discrepancy, reconciliation, "where is X") — query the relevant models, build diagnostic scripts.
- **Bug report** (errors, unexpected behavior, broken UI) — full codebase investigation, check recent changes, search past tickets. Consider `rollbar` (`mcp__rollbar__list-items` / `get-item-details`) for the error signature.

Then check the runbook INDEX for a matching scenario. **If there is an exact match, read that scenario file and go straight to the validation gate (Phase 1d)** — a runbook match does *not* let you skip validation; confirm the specific records are in the state the runbook assumes before recommending its fix. If a *near* match exists, read it as a starting point and adapt.

### Phase 1c — Investigate (parallelize where possible)

- **Search the codebase** in `$GREYBEARD_DATA/sources/{repo}/` — find related models, controllers, services, jobs. If the affected area is inside `domains/`, read that domain's `CLAUDE.md`.
- **Read the domain knowledge** for the files you found: `python3 ${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/domain-context.py {repo} --sources "$GREYBEARD_DATA/sources/{repo}" <files>`. Its recorded rules tell you what the data is supposed to look like, so a ticket asking for a change that breaks one is a question for the requester, not a fix to hand over. Its watch-outs are things to check in the snippets; an open question the ticket answers goes in the closing notes. A rule marked `Stale?`, or a file with many commits since extraction, is a hint; check the code. Say in one line when the repo has no knowledge base.
- **Check recent changes** for the affected paths:
  - `git -C "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/{repo}" log --oneline --since="2 weeks ago" -- <paths>`
  - Merged PRs for the keywords: the GitHub MCP PR-list or issue-search tool (fallback: `gh pr list --state merged --search "<keywords>" --limit 5` from the repo clone)
  - If relevant, read the diff; note whether the fix is deployed or only on `main`.
- **Search similar past tickets** with `mcp__atlassian__searchJiraIssuesUsingJql` (same `cloudId`). Build JQL from summary terms, e.g. `project = OPS AND status = Done AND summary ~ "extend plan" ORDER BY created DESC`. Read the resolution (usually in the comments) of the top 2–3. If a match carries a `<TICKET-ID>.md` attachment, download and read it.
- **Identify escalation contacts:**
  - Git expertise: `git -C "${GREYBEARD_DATA:-$HOME/.greybeard-data}/sources/{repo}" log --since="6 months ago" --format='%an' -- <paths> | sort | uniq -c | sort -rn | head -5`.
  - Past handlers: the `assignee` of similar resolved on-call tickets.
  - Static map: `$GREYBEARD_DATA/overlays/on-call/ESCALATION-MAP.md` for non-code contacts (finance, ops), when it exists.

Calibrate depth to ticket type. An ops change with a runbook match needs minutes, not an hour.

### Phase 1d — Validate the hypothesis with read-only snippets (REQUIRED before any data-change proposal)

By now you have a hypothesis about the root cause. **You must confirm it against the real records before recommending any change to data or state.** Do not skip this — a plausible-but-wrong hypothesis is how on-call turns one incident into two. A runbook match does not exempt you: verify the records are actually in the state the runbook assumes.

**Who runs them.** With a console runner for the app, you run each snippet through it, read its `OUT ` lines, and carry on. A snippet the runner refuses (it rejects writes, raw SQL, outside calls, job enqueues, and printing personal fields) gets rewritten, never worked around. Without a runner, the engineer runs every snippet and reports back: hand over read-only snippets and wait. Either way:

- Write **one or more read-only snippets** that prove or disprove the hypothesis. Prefer **several small, focused snippets** over one big one when there are distinct things to confirm (does the record exist? what state is it in? what related records hang off it? does the guard condition actually hold?).
- Snippets must be **strictly read-only** — only queries, reads, and `puts`. No `update`/`create`/`destroy`/`save`/`!` mutators, no service-object calls with side effects, no writes of any kind. If you need a write to learn something, you're doing it wrong — find a read that answers it.
- **Make each snippet complete — don't offload lookups to the engineer.** Bake in every value you can derive: pull IDs, group numbers, and dates straight from the ticket; reuse values the engineer already reported from an earlier snippet; and chain lookups inside one snippet (find the record, then read its associations in the same script) instead of asking for an intermediate value. A snippet should be runnable as-is. Only leave a `# fill in` placeholder for a value that genuinely isn't known yet and can't be derived — and when that happens, prefer making a first read-only snippet that *discovers* it over asking the engineer to supply it. (This is the opposite of the generic runbook files, which keep `var = nil # fill in` because they're reusable and PHI-safe — here you're instantiating for one real ticket.)
- **One snippet at a time when they chain.** If a later check needs a value from an earlier check's output, send them sequentially: give the first, wait for the reported output, then give the next with that value baked in. Only batch snippets together when they're independent (none consumes another's output).
- Give **clearly-labeled `puts` output** so the reported result is unambiguous. With a runner, every line you need starts with `OUT ` and holds counts, booleans and IDs; IDs to feed into another app's snippet go on `PAYLOAD ` lines, which land in a file instead of the transcript.
- **Without a runner, snippets go inline in the reply**, one code block per round. Do not move them to a linked file; a linked file is only for member identifiers on production tickets.
- **State up front what result confirms vs. refutes the hypothesis**, so the report back is decisive. Handing over, phrase it as "run this and tell me X" — never "let me check."
- **Wait for the output.** Only proceed to a proposal once the read-back confirms the hypothesis. If it refutes it, revise and validate again — loop here as many times as needed. Never present a data-change fix built on an unconfirmed hypothesis.

This gate applies hardest to **ops data changes** and **data investigations**, but validate before any bug fix that would touch data too. Pure "here's where the code is" answers with no data change are the only thing that can skip it.

### Phase 1e — Propose a solution

Only after the validation gate (Phase 1d) has confirmed the hypothesis.

**First, check for self-service.** If the reporter could resolve this themselves (admin UI, an ops/finance workflow, a documented non-eng procedure), push back: acknowledge the request, explain the self-service path with specific steps (screen, button, workflow), and offer to help if they hit issues. Be helpful, not dismissive. Then note it as a self-service redirect for the capture phase.

**If no self-service option exists,** lead with impact, not internals. The default output is a **short, plain-language summary** an on-call engineer or a non-eng stakeholder can act on in seconds — hold the deep technical detail back and offer to expand it. You still did the full investigation (Phases 1c–1d); this is about what you surface *first*, not what you know.

**Open with three tight parts (a few sentences total, no jargon):**

- **What's happening** — what the affected person experiences and can't do. ("A member's dependents can't see their invite cards, so they can't create accounts." Not "`registration_token` cooldown in `DashboardView`.")
- **Impact** — who and how many are affected, the member/business consequence, and urgency: blocking vs. degraded vs. cosmetic, one member vs. a whole group vs. systemic.
- **Recommendation** — the fix (or self-service path) in one plain sentence, whether it's low-risk, and whether you can do it now or need approval/input.

**Then go only as deep as the moment needs:**

- If the fix is a **data change**, write the fix script with `APPLY = false` at the top and every write behind `if APPLY`, printing what it would change. With a runner, run it in preview mode yourself and report what it would change; then propose it with what the preview showed and its approval code, and ask the engineer to approve. Run the write command `consoles.md` names only after they approve that fix in the thread; never on an earlier or implied approval. Without a write command, hand over the same script with `APPLY = true` to paste. Without one, hand over the read-only validation snippet(s) from Phase 1d (the human runs them), then the fix script. Keep the framing plain even though the script itself is technical.
- **Offer the technical breakdown; don't dump it.** Close with a one-liner inviting expansion — e.g. *"Say the word for root cause, exact code paths, the console script, prior tickets, or who to loop in."* Expand a section only when asked, or when it's genuinely needed to execute the fix.

Keep this depth **ready on request** (only applicable ones — don't pad with "None found"):

- **Root cause** — the code-level why (file:line, service/method, the specific condition).
- **Affected area** — key files and modules.
- **Proposed fix (full)** — specific code changes with file paths and line numbers, or a console script. Make any console script **complete** — bake in values confirmed during Phase 1d rather than leaving `# fill in` placeholders — and keep the read-only preview / idempotent guard.
- **Runbook match** — the matched scenario file and any ticket-specific adaptation; note drift from current code.
- **Recent changes** — relevant commits/PRs; whether deployed or only on `main`.
- **Prior art** — similar past tickets and how they were resolved.
- **Risk assessment** — low/medium/high, what could go wrong.
- **Quick fix vs. proper fix** — if there's a tradeoff.
- **Who to talk to** — code experts (git blame) and past handlers.
- **Bugs surfaced** — genuine code defects noticed during investigation, distinct from this ticket's immediate fix (a guard that misfires, a hardcoded wrong value, a path that errors for anyone). Flag them so `capture` can log real defects to the **On-call bugs** Linear project.

## Guidelines

- **GitHub access: MCP first, `gh` as fallback.** Use the GitHub MCP tools (`mcp__GitHub__*`) for reading PRs, issues, files, reviews, and comments and for posting comments and reviews. They run inside the agent's process, so the shell sandbox, its TLS proxy, and the keychain never get in the way. Fall back to the `gh` command only when the MCP is not connected yet (it starts through npx and can lag at session start); `gh` is excluded from the sandbox, so it works without a retry. Pushing local commits is always plain `git`; the MCP cannot push a branch.
- **Lead concise and impact-first; go deep on demand.** Open with plain-language impact/UX and a recommendation an on-call engineer can act on in seconds. Keep root cause, code paths, scripts, and prior art ready but offer them rather than dumping them. Technical depth is available, not absent.
- **Confirm the hypothesis with read-only snippets before recommending any data change (Phase 1d) — this is non-negotiable.** Run them through the console runner when there is one; otherwise the engineer runs them and reports back. You run a write only through the write command, and only after the engineer approves that specific fix in the thread.
- Be specific — exact files, line numbers, methods.
- Don't propose changes to code you haven't read.
- If ambiguous, list the most likely interpretations and investigate the top one.
- If you can't find the root cause, say so and suggest diagnostic steps.
- **Don't assert operational details you haven't verified.** Schedules, cron cadence, worker triggers must be confirmed by reading the code — never assume something runs automatically. If you don't know, go check.
- **A runbook is a starting point, not a guarantee.** Spot-check the key code paths it relies on before recommending it; the codebase drifts. If you find drift, use the current code as source of truth and flag it for the capture phase.

## Next

Hand the analysis to the engineer for review. When `--unattended`, the analysis is: the three-part summary, what each snippet showed (its `OUT ` lines, briefly), the proposed fix with what its preview would change and its approval code (ending with a plain request to approve it) or the self-service path, and a numbered list of anything you would have asked mid-run. Then close with two things, in this order:

1. **A paste-ready reply draft.** Two to four sentences in the engineer's voice for the channel the ticket came from (Slack thread or Jira comment): impact first, written to conclude the ticket so it needs no answer back: raise anything the reporter may want to know, then say where to go if more is needed (reply here or open a new ticket). Ask a question only when the ticket cannot be resolved without the answer. Nothing about the fix mechanism, no programming plumbing, no em dashes. Put it in its own code block with no preamble so it can be copied as-is. Don't post it until the engineer says "close" (see Close).
2. **One line:** `Say "close" to post the reply, mark the ticket Done, capture it and file the bug.` Leave out "and file the bug" when Bugs surfaced is empty.

Do not offer `publish` here. Mention it only when the engineer asks to put the analysis on the ticket.

**When Phase 0 redirects the ticket,** the whole output is short:

1. **One line:** the bucket and why, naming the criterion or pattern from `intake.md` it matched, and the closest calibration ticket if one fits.
2. **The quick answer,** only when `intake.md` allows one for the bucket: the number, its definition and source, and its caveats.
3. **A paste-ready redirect comment** in its own code block, with no preamble, in the tone `intake.md` sets: thank them, say where the request goes with the link, say what would bring it back to on-call, and say the ticket will be closed. Don't post it or close the ticket before "close".

Then one line: `Say "close" to post the redirect and mark the ticket Done.` No capture follows a redirect.

## Close

"close" in the thread is the engineer's go-ahead for every step below, using the reply or redirect as last drafted or as edited in the thread since. Post nothing before it.

1. **Post the reply** as a comment on the ticket: the ticket command's comment from `consoles.md` (write the text to a file under `$TMPDIR` first), otherwise the Atlassian connector. When the draft was for a Slack thread, skip this and say so.
2. **Mark the ticket Done**, the same way.
3. **Capture** (`pipeline/03-capture.md`), unless this was a redirect.
4. **File the bugs** listed under Bugs surfaced in the On-call bugs project, deduping first as in Phase 3e. Naming them in the analysis was the confirmation Phase 3e asks for; when a bug's draft changes materially from what the analysis said, show it and wait.

End with one short list: the comment link, the ticket's new status, the capture commit, and each bug's identifier. A triage thread leaves nothing for `tidy`; archiving the thread is enough.
