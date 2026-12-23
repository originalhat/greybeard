---
name: on-call
description: >-
  Triage engineering on-call tickets and turn each resolution into durable
  knowledge. Use when the user says "triage", "triage <Jira ticket URL>", gives
  a bare ticket ID, or pastes an on-call problem description. Investigates
  the code, confirms the root-cause hypothesis with read-only snippets, and
  proposes a fix. Five verbs: triage, on-call publish, on-call capture, on-call
  curate, on-call sync. Builds a self-improving hierarchy of runbooks plus a
  PHI-free audit trail. Needs the atlassian (JIRA) MCP.
---

> Greybeard root: `${CLAUDE_PLUGIN_ROOT}`. Read `${GREYBEARD_ROOT}` in the workflow files as this path, and follow `${CLAUDE_PLUGIN_ROOT}/workflows/RUNTIME.md` for model tiers, subagents and tool names.

# On-Call

Triage on-call tickets and turn resolutions into durable runbooks + a PHI-free
audit trail.

**Trigger:** `triage <Jira ticket URL>` / `triage <ticket-id>` (e.g. `triage OPS-1477`)
/ a pasted problem description, optionally `in <repo>`. The other verbs keep the
`on-call` prefix: `on-call publish|capture|curate|sync`.

**Run:** execute `${CLAUDE_PLUGIN_ROOT}/workflows/on-call/AGENTS.md`.

That file holds the 5-phase `pipeline/` (triage → publish → capture → curate →
sync), the `context/` authoring standard, and `templates/`. Team specifics (repos, PHI
rules, runbook domains, escalation map) are in `$GREYBEARD_DATA/overlays/`.
Runbooks and audit logs — the source of truth — live in
`$GREYBEARD_DATA/output/on-call/` (default `~/.greybeard-data/`), kept
PHI/PII-free; the JIRA ticket ID is the pointer to real identifiers.

**Setup:** the `atlassian` (JIRA) MCP is declared in the plugin's `.mcp.json`.
Wire it up (cloud and project key from `$GREYBEARD_DATA/overlays/trackers.md`) before running
against real tickets. Until then, `triage` works on a pasted description.
