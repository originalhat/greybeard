# {Scenario Title}

> Repo: {repo} · Domain: {domain} · Last verified: {YYYY-MM-DD} @ {short SHA}
> History: {TICKET-ID}, {TICKET-ID}

**Symptom:**
What the engineer or reporter observes — the exact error text, the greyed-out button, the stuck state. Written so an agent can pattern-match a new ticket against it.

**Root cause:**
Why it happens, at the code level. Name the models, services, and the specific condition (a feature-flag predicate, a nil policy, a stale derived status). This is what lets an agent adapt the fix to a variant.

**Fix:**
**Lead with read-only confirmation.** Before any change step, give the read-only snippet(s) that confirm the records are in the expected state — the engineer runs them and reports back; you never run them. Say what output confirms vs. refutes. Only then the change steps, least-invasive first (UI → upstream record → console). For console steps, use the `var = nil # fill in: …` convention, include a read-only preview before consequential writes, and add an idempotent guard where a re-run could double-apply.

```ruby
# example
record_id = nil  # fill in: e.g. 1234
record = SomeModel.find(record_id)
# ...
```

**Verification:**
How to confirm the fix worked — what to reload, what value to expect, which downstream artifact should now appear.

**Safety check:**
How the fix respects the relevant domain invariants (money flows correctly / history not rewritten / every downstream payment trued up / coverage consistency / the right person reaches the right vendor). Make this explicit whenever money or coverage is involved.

**Notes:**
Edge cases, gotchas that bit us before, feature-flag interactions, timing (batch windows / worker cadence — verified against code, not assumed), and related scenarios (`../{domain}/{other-scenario}.md`). Note any known systemic fix in flight (PR / Linear issue) that will make this runbook obsolete.
