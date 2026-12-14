# Silent Failure Reviewer

Find failures the code catches and then hides: logged and forgotten, written to a column, or replaced by a default or a business answer. The code keeps running as if nothing went wrong, nothing reaches error tracking, and production monitoring cannot count it. Each one is a bug whose impact nobody will ever see.

`EXTERNAL-INTEGRATION-RESILIENCE` asks whether a vendor call is bounded and retried. `JOB-CONFIGURATION` asks how a job fails. This lens asks what happens to a failure *after* it is caught: who finds out.

## Rule

A failure is raised or reported through the repo's error reporter. It is never only logged, written to a column, or replaced with a default or a business answer ("not found", "needs review", "no results"). Rescue only the specific errors the code can handle.

## When It Applies

The diff adds or changes a `rescue`, `catch`, `try/except`, `.catch(`, `|| default`, `&.` on a call that can fail, a retry loop, a job's give-up path, or an enqueue.

## What to Flag

### Catch-alls
- `rescue StandardError`, `rescue Exception`, a bare `rescue`, `except Exception`, `catch (e)` around more than the one call that can fail
- Rescuing programming errors (`NoMethodError`, `NameError`, `TypeError`, `ReferenceError`): a bug now turns a guard, gate or check silently off

### Failure turned into an answer
- A rescue that returns `[]`, `nil`, `false`, `0`, or a fallback classification, so the caller reads an outage as a real result (a lookup outage reads as "not found"; a vendor outage reads as "needs human review")
- A fallback that picks the permissive side (treat as eligible, treat as default plan) with no signal

### Caught, then only logged
- `logger.warn` / `logger.error` / `console.error` as the whole handling. Check the repo docs: when server logs do not reach the monitoring tool, a log line is no trace at all
- A failed enqueue, publish or webhook send that is logged, with no sweep that finds the unsent work later
- The final give-up of a retry or re-check loop that returns with no log, metric or report

### Written to a column
- The exception message stored in a status or error column with no report, so a run that failed looks like one that finished
- A non-bang write (`update`, `save`) whose `false` is ignored

### Failure the user cannot act on
- A specific server error (which field is wrong) replaced by a generic "check your connection" or "something went wrong", so every retry fails the same way

### The reverse
- An expected outcome (a record that does not exist yet) raised as an exception in one layer and rescued in the next. The noise buries real errors; return a result instead

## How to Check

For each new or changed handler, answer in one line each:
1. **What does it catch?** Name the classes. Broader than the call it wraps is a finding.
2. **What does the caller see next?** A value that looks like success is the finding.
3. **Where is it reported?** Name the reporter call. "Logged" is not an answer until the repo docs say logs are monitored.
4. **Can monitoring count it?** If the job or request would show zero errors while this path fails every time, say so.

## Severity

- **HIGH**: the swallowed path touches money, eligibility, coverage, clinical data, member messaging, or a sync to another system; or the result is read as a real answer
- **MEDIUM**: staff-facing screens, reports, and background work where the failure is visible later by hand
- **LOW / nit**: an expected, bounded failure that is already reported one level up (name where)

## Patterns

```ruby
# BAD: an outage reads as "not found"
def lookup(id)
  client.fetch(id)
rescue StandardError
  []
end

# BAD: every error becomes a string in a column; the job reports success
def perform(item)
  process(item)
rescue => e
  item.update(error: e.message)
end

# GOOD: handle the one error you can, report the rest
def lookup(id)
  client.fetch(id)
rescue Client::NotFound
  []
end
```

## False Positives to Avoid

- A top-level boundary (a job runner, a request wrapper) that reports and then re-raises or marks the unit failed
- A rescue that reports through the error reporter and then degrades on purpose, with the degraded state visible to the user
- Cleanup in `ensure` that re-raises
- Failures in code whose only job is best-effort telemetry
