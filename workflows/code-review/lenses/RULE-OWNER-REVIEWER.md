# Rule Owner Reviewer

One rule, one owner. When the diff adds or changes a rule about some data, every path that can break the rule must decide it the same way, through one method. When the diff adds a second way to create a record that the repo already creates, it should go through the existing path.

## When It Applies

The diff adds or changes any of these:
- a validation, a unique index or constraint, or a rescue for a constraint clash
- a new error code returned when the rule fails
- a mapping from an outside field to a stored one (a privacy flag from the caller, a status, a default)
- an endpoint, job, listener or service that creates or updates a kind of record that code on `origin/main` already creates

Otherwise pass without comment.

## Step 1: List Every Path

For each rule, find every path that writes the data or handles the failure. Look at both create and update in each controller, and at jobs, listeners, services, scripts, console runbooks, `update_column(s)`, `insert_all` and raw SQL. Search by the column and the error (`individual_uuid`, `RecordNotUnique`, `:taken`), not by the name of the new method. The paths the diff does not touch are the ones that get missed.

Write a table into the finding: path | what happens when the rule fails | what the caller sees.

## Step 2: Do the Paths Agree?

Each transport can report the failure in its own way: an API returns an error, a job reports to error tracking. The **decision** must be the same everywhere: is the record saved, which record keeps the value, what is kept, what is dropped. Flag:

- Two paths that make different decisions about the same failure with no stated reason. For example, create returns a 422, update returns a 422 only in some cases, and a job saves the record without the value.
- The decision written out in each caller (a pre-check query, a rescue, a re-query) instead of in one method on the model that owns the data.
- A diff that adds the rule to the paths it touches and leaves another writer deciding differently. Code-review step 8 already says a diff that adds a rule owns the other writers.

Fix: one method on the model that returns a named outcome, and callers that map the outcome to their own response.

```ruby
# BAD: three callers, three decisions
# controller#create: rescue RecordNotUnique -> 422
# controller#update: 422 only when the validation fires
# ProvisionJob: skip the uuid and save

# GOOD: one owner, callers map the outcome
case patient.save_with_individual!(uuid)
when :assigned, :already_theirs then render json: patient
when :held_by_other then render_error("DUPLICATE_INDIVIDUAL_UUID")
end
```

## Step 3: A Second Creation Path

When the diff adds a path that creates a record an existing path already creates (a new kind of patient next to the patient create endpoint, a bulk endpoint next to the single one):

1. Name the existing path as a `file:line` on `origin/main`.
2. List what it does besides the insert: validations, normalization, defaults, flags read from the caller, error names, outbound side effects.
3. For each one, does the new path call the same code, copy it, or skip it?

Each copy and each skip is a finding, and together they are **one** finding: the new path is a second implementation. Copies drift, and review finds the drift one round at a time. The fix is one creation path with a small branch for what the new kind needs, with the new endpoint as a thin caller. A bulk endpoint that takes "the whole set" is a design choice too: ask whether one call per record through the existing path would be enough.

## Reporting

Name the paths and their decisions in the consequence: "The same clash has three outcomes: create refuses it, update refuses only a different patient, and the job saves the patient without the id." The fix names the owner method.

## Severity

- **HIGH**: paths make different decisions about what is saved; a second creation path copies rules that have already drifted
- **MEDIUM**: paths agree today, but each one decides inline, and the diff adds another copy
- **Nit**: one shared method decides, and a caller only formats its response differently

## False Positives to Avoid

- Differences in transport only (an API error vs a job report) when one method makes the decision
- A difference the ticket states, or a comment next to the code explains
- Read-only paths

On care_platform #1274, the API create, the API update and a provisioning job handled one identity clash in three different ways, and human review called it brittle. On #1275, a bulk endpoint had its own creation logic next to the patient create endpoint. Four review rounds fixed drifted copies one at a time (sex overwrite, a privacy flag, error-name case, the identity clash). Human review replaced it with one shared creation path.
