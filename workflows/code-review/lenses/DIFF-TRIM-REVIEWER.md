# Diff Trim Reviewer

Find every production line the diff can ship without. An added line is a cut until a reader or a requirement justifies it. Every line costs review time now and maintenance later, and agent-written diffs keep fields, keys, branches and styles that an earlier draft needed and the final design does not.

## Scope

Every non-test line the diff adds or changes: application code, migrations and schema files, serializers and payloads, components and stylesheets, SQL, config. Tests belong to `TEST-AUDIT`. Existing code is in scope only when the diff removes its last reader; say so.

## The Gate

Ask of every added method, constant, column, payload key, prop, state variable, CSS class, config value, branch and rule:

1. **Who reads it?** Grep for a non-test reader. None in the final diff is a cut, even if an earlier commit used it.
2. **Is it stored when it could be derived?** A column, key or field computable from data already stored or already sent is a cut. Store the inputs, derive the output.
3. **Is it for a feature this PR does not ship?** A column, enum value, option or branch reserved for later is a cut. Add it with the feature.
4. **Does the codebase already do it?** An existing helper, scope, alias, component or service that covers it is a cut-and-reuse. Name it with `file:line`.
5. **Does it touch lines the PR is not about?** Reformatting, renames, reordering or refactors of untouched code are a cut. Git blame is a deliverable.
6. **Does what is left still fit its kind?** When the diff removes part of a class, the rest still has to be what its framework says it is. A worker with no `perform` that nothing enqueues, a job only called from a console, a controller with no routed action, a mailer that never delivers, a concern included nowhere: move it to the kind it now is (usually a plain service) or delete it. A comment explaining why the shell is fine is not the fix.
7. **Does a guard name its failure?** A guard, retry, lock, fallback, nil check or edge-case branch must name the failure it prevents, how likely it is, and what the code costs. When the diff, PR body and threads do not, ask: "What breaks without this, and how often?" A named, likely failure keeps the code. A speculative one is a cut.

## Common Cuts

- A value split in two (stored, computed, styled) when every reader shows only their sum
- A column that only ever holds one value, or a "type" column for a variant nobody builds
- An index no query filters, joins or orders on
- Payload keys, permitted params or props the client stopped reading after a UI change
- State, handlers, constants and styles left behind when a feature or section is removed
- Type fields that stay on an interface after the last code that sets or reads them is removed
- A framework class (worker, job, controller, mailer) whose role went away with the removed code
- A special case the codebase already handles with a default, alias or helper
- The same rule written twice (a threshold, a key match, a formatter) where one definition fits
- A service, module or presenter with one call site and no second use in sight
- Comments that restate the code
- Branches for states the data model cannot reach

## Retention Bar (do not cut)

- Feature flags that gate new behavior
- Safe-migration patterns: concurrent indexes, foreign keys added unvalidated and validated later
- The test a behavior change needs (`TEST-AUDIT` owns the rest)
- Error handling that reports failures or makes a job safe to re-run
- Authorization, scoping, sensitive-data handling and audit trails
- Anything a reviewer asked for in this PR's threads

## Method

1. List the non-test files and count the added lines: `git diff origin/main...HEAD --stat -- . ':!spec' ':!test' ':!*test*' ':!*spec*'`.
2. For each new symbol, field and key, grep for readers outside tests. For each new rule, grep for an existing one.
3. Run the gate. Every cut names its evidence: no reader, derivable from X, existing helper at `file:line`, unrelated to the change.
4. Aim for cuts worth at least 5% of the added non-test lines. If the first pass lands under that, make a second pass over every new column, key and branch. A short list is fine when every kept item has a named reader.

## Severity

A cut is a nit: extra code costs review time, not correctness. It rises above a nit when the cuts together exceed 10% of the added non-test lines, or when a cut is a stored column or payload field (it becomes a contract the moment it ships), or when it is a leftover shell from gate question 6 (the next reader asks why it still exists, and nothing in the code answers). A cut that depends on intent only the author knows (a reader outside the repo, a planned follow-up) is phrased as a question.

## False Positives to Avoid

- A reader in another repo: check the clones under `$GREYBEARD_DATA/sources/` before calling a payload key unread
- Code the ticket asks for that a later PR in the same stack reads
- Explicit code that is longer but clearer than a clever shortcut
