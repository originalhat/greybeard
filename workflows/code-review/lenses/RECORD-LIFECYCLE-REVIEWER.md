# Record Lifecycle Reviewer

A record is created once, and then it changes for a long time. It is updated, ended, archived and merged, and the records it points at change too. Find rules written for the moment of creation that break a later step, and timestamps that make a record "current" before it should be.

## When It Applies

The diff adds or changes a model validation, a period (`started_at`/`ended_at`, effective and termination dates), an `active` or `current` scope, or a transition method (`end!`, `archive!`, `discard`, `cancel`, a merge). Otherwise pass without comment.

## Check 1: Does a Validation Block a Later Step?

For each validation the diff adds, ask: is this about the record as it was created, or about something that must always be true?

A validation that reads another record's state (the linked record is a dependent's, the plan is active, the user has a role) or a value that changes over time (age, status) runs on **every** save. List every later write to the record: transition methods, updates from jobs, merges, soft deletes. For each one, ask whether the condition can have become false by then for a legitimate reason. If it can, that transition raises, and the record can never be ended or changed again.

```ruby
# BAD: ending the link raises once the linked record is no longer a dependent's
validate :member_must_be_dependent

# GOOD: a creation precondition runs on create
validate :member_must_be_dependent, on: :create
```

Fix: `on: :create` for creation preconditions, and a spec that runs the transition after the condition has changed.

## Check 2: Timestamps a Caller Sets

- A start time taken from a caller or a param: can it be in the future? If the event happens at creation (a link starts when it is made), the server stamps it and does not take it as input.
- Every `active` or `current` scope checks both ends: started (`started_at <= now`) and not ended (`ended_at` is null or later than now). A scope that checks only the end counts records that have not started.
- A finding of the form "X breaks when the value is in the future" is fixed at the input first: stamp or validate the value, then fix the readers. A clamp in one reader leaves every other reader wrong.

```ruby
# BAD: a link that starts next month is active today
scope :active, -> { where(ended_at: nil) }

# GOOD
scope :active, -> { where(started_at: ..Time.current, ended_at: nil) }
```

## Check 3: Each Transition From Each State

- Name the states the record can reach, including those it reaches because a related record changed (an age-out, a plan that ended, a merge).
- For each transition method, check that it works from each of those states, and that calling it twice is a no-op.
- A transition that saves the whole record runs every validation. A transition that must always work (ending, archiving) either uses only the columns it owns or has validations that do not block it.

Date-range arithmetic (inclusive and exclusive ends, timezones) belongs to `INVARIANTS`. This lens owns which rules run when.

## Reporting

Name the later step that fails and the real event that leads to it: "Once the dependent's record becomes their own, ending the link raises, so the link stays active forever."

## Severity

- **HIGH**: a transition raises from a state that real data reaches; an `active` scope includes records that have not started or have already ended
- **MEDIUM**: a caller-set timestamp with no bound and no current reader that misuses it
- **Nit**: a creation precondition that runs on every save where no transition can change it

## False Positives to Avoid

- Validations of the record's own columns that must hold on every save (presence, format)
- Future dates the domain uses on purpose (a scheduled start, an upcoming coverage period) when the scopes that read them check the start

On care_platform #1274, a link model validated the linked record on every save, and human review pointed out that ending the link would raise after the record legitimately changed. The same review asked about future start dates in the `active` scope. Round 1 of our own review had found that a future start made `end!` raise, but fixed it with a clamp in `end!` and left the input and the scope unchanged.
