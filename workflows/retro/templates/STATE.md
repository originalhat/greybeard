# State

`$RETRO_HOME/state.json`. Read at the start of every run, written at the end of every run and every apply.

```json
{
  "lastRunAt": 1789747213000,
  "lastWalkthroughAt": null,
  "reviewedThreadIds": ["thr_…"],
  "suggestions": [
    {
      "id": "S-20260918-3",
      "category": "config",
      "ladder": 1,
      "target": "~/.claude/settings.json",
      "summary": "Exclude git push/fetch/pull and gh from the sandbox; allow the docker socket",
      "magnitude": "8/46 threads · 11 occurrences · 0 corrections, 2 steers · 11 failed commands · ~25 min lost",
      "effort": "small",
      "value": "high",
      "confidence": "high",
      "impact": {
        "before": "Every compound fetch or gh call is denied inside the sandbox and retried outside it.",
        "after": "Compound fetch and gh calls run on the first attempt; standalone ones are unchanged.",
        "verify": "gh api rate_limit | head -1 succeeds in a new thread; next retro counts 0 sandboxed gh or fetch failures"
      },
      "rollback": "git -C ~/workspace/agent-ops revert 378561a",
      "evidenceThreadIds": ["thr_…"],
      "status": "accepted",
      "autoApplied": false,
      "proposedAt": 1789747213000,
      "reportDate": "2026-09-18",
      "lastEvidenceAt": 1789750000000,
      "resolvedAt": 1789760000000,
      "reason": "Applied as a settings change instead of the proposed AGENTS.md rule.",
      "commits": {"agent-ops": "378561a"},
      "ticket": null,
      "supersedes": [],
      "supersededBy": null
    },
    {
      "id": "O-20261221-1",
      "track": "loop",
      "summary": "Review keeps passing PRs that human reviewers then flag for the same kind of issue",
      "magnitude": "3/22 threads · 4 escaped misses · 2 found in human review",
      "size": "medium",
      "loop": {
        "signal": "human review comments on PRs the review passed",
        "sensor": "calibrate runs on every merged PR with human review",
        "destination": "review lenses and REVIEWER-PRIORS",
        "cadence": "every merge"
      },
      "payoff": "Fewer human-caught findings per reviewed PR, read from calibration.md",
      "firstStep": "Count the last month's never-raised entries in calibration.md by lens",
      "evidenceThreadIds": ["thr_…"],
      "status": "proposed",
      "designNote": null,
      "ticket": null,
      "complements": ["S-20261221-2"],
      "proposedAt": 1797800000000,
      "reportDate": "2026-12-21",
      "lastEvidenceAt": 1797800000000
    }
  ]
}
```

## Status vocabulary

- `proposed`: in a report, waiting for the user. Fresh evidence attaches here.
- `accepted`: applied (by auto-apply when `autoApplied` is true, otherwise on approval), or tracked in `BACKLOG.md` or by a ticket for large work (`ticket` holds the ticket id, or `"BACKLOG.md"`). `reason` says what was actually done and how it differed from the proposal.
- `rejected`: the user said no. Keep their reason. **Never re-propose**; if the same pattern recurs, it goes in observations with a pointer to the rejected id.
- `deferred`: the user was not sure. Re-present only when `lastEvidenceAt` moves.
- `queued`: targets the knowledge flow, so it went to `knowledge/queue/` for `retro knowledge` to decide. Never re-proposed here.
- `handed-off`: approved or auto-eligible, but the sandbox or classifier refused the write; the user has the commands. Phase 1 of each run runs `impact.verify` and flips it to `accepted` once it passes.
- `rolled-back`: applied, then undone with `retro rollback`. Treated like `rejected` for auto-apply; re-proposed only with new evidence that addresses the rollback reason.

## Knowledge mode

`retro knowledge` keeps the same shape in `$RETRO_HOME/knowledge/state.json`. Its entries carry, beside the usual `id` (`K-YYYYMMDD-n`), `target`, `summary`, `evidenceThreadIds`, `commits`, `rollback` and `reason`:

```json
{ "id": "K-20261004-1", "mode": "knowledge", "self": false, "appliedOn": "2026-10-04", "status": "accepted",
  "metric": "demotion-rate", "metricRepo": null, "judgement": "pending" }
```

`status` is `accepted` or `rolled-back`; `judgement` is `pending`, `better`, `same`, `worse` or `too-early`; data hygiene has `metric` and `judgement` `none`. The file also has `knowledgeLastRunAt` and `knowledgeRuns`:

```json
{ "date": "2026-10-04", "result": "changed", "lensesWithFindings": ["INDEX-MISSES"] }
```

`result` is `changed`, `no easy wins` or `skipped`. `scripts/knowledge-fence.py` reads `mode`, `appliedOn`, `self`, `status`, `judgement`, `commits` and `knowledgeRuns`.

## Rules

- Ids are `S-YYYYMMDD-n` for suggestions and `O-YYYYMMDD-n` for feedback-loop opportunities, unique forever; `n` restarts each day per prefix.
- `ooo: true` marks an entry decided by a `retro --ooo` run, and `oooReason` says why it was left for the user. The top-level `lastWalkthroughAt` (epoch ms, null until the first walkthrough) separates the out-of-office changes the user has seen from those they haven't (`pipeline/05-apply.md` § Out of office).
- `track` is `inefficiency` (the default when missing, for entries written before the field existed) or `loop`. Opportunities use `proposed`, `accepted` (a design note written, a ticket if one was opened), `rejected`, and `deferred`; they are never auto-applied and carry no `rollback`, `ladder`, `value`, or `confidence`.
- `reviewedThreadIds` is a set. A thread is re-read only when its `updatedAt` passes `lastRunAt`.
- `commits` maps a repo nickname to the short sha, one entry per repo touched.
- `value` and `confidence` are `high` or `low` (see `pipeline/03a-inefficiencies.md` step 6). Suggestions from before the 2x2 may carry `medium` confidence; read it as `low`.
- `impact` holds the Before, After, and How we'll know lines from `templates/SUGGESTION.md`; `rollback` is the one step that undoes the change.
- The file is committed with every change when `RETRO_HOME` is in a git repo.
