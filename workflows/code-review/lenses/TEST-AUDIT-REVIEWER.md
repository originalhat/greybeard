# Test Audit Reviewer

Cut every test the diff adds that does not protect something. This is the counterweight to `TESTING-COVERAGE`: that lens asks for the test a behavior change is missing, this one removes the tests a diff did not need. Agent-written diffs add a test per method, per input and per layer; most restate the code or repeat a stronger test, and each one costs reading time on every later change and breaks on every refactor. The target is one test per behavior at its strongest boundary.

## Scope

Every test the diff adds or changes, and every production line the diff adds only so a test can reach it. An existing test is in scope only when a test this diff adds makes it redundant; say which.

## The Gate

Answer four questions for every added or changed test. A missing answer is a finding.

1. **What does it protect?** An observable behavior, a business rule, or a contract another system reads.
2. **What regression turns it red?** Name the one-line code change.
3. **Why does no other test catch that regression?** Each behavior has one owner test at the strongest boundary (the request test, the service test, the rendered component). Two tests that go red on the same regression are one too many. Another layer needs its own distinct risk.
4. **Does it need a seam production does not use?** A private method made public, an export or accessor only the test reads, a test id where user-visible text exists, an injection hook. Test at the real boundary and delete the seam.

## Common Cuts

- No meaningful assertion: "does not raise" as the only check, `be_present`, `toBeDefined()`, a snapshot nobody reads
- Restating the declaration: an association or validation matcher for a database constraint, a constant equal to its literal, an enum that has its values
- The expected value built by the code under test, or a mock whose return value the test then asserts
- Stubbing the method under test, or asserting only that an internal method was called
- Duplicate contracts: the same scenario at model, service and request level; several examples that vary an input without changing the branch; a copied setup that asserts one more attribute (merge into a table instead)
- Tests of private methods the public path already exercises
- Inventory tests that list every column, key, route or flag and fail on every addition
- Source greps: a test that reads a file and matches a string
- A negative test that passes for the wrong reason (a not-found where it claims a permission denial, a validation failure on a different attribute)
- A name that promises more than the assertion checks
- Data tests that cannot fail given the SQL (a not-null check on a coalesced column)

## Retention Bar (do not cut)

- The last test that fails without the PR's behavior change. If three cover one change, keep the strongest.
- One test per distinct branch the diff adds: the positive path, the negative branch, the failure path, the boundary. Input variations inside one branch are duplicates.
- Authorization and scoping, sensitive data, money, dates and windows, migrations and backfills, file formats and API shapes another system reads, uniqueness on a table's grain.
- Call order when a user or a partner can see it.
- One regression test for a real bug, at the owner boundary.

Slow or static is not a reason to cut. Name the other test that turns red on the same regression before calling a test redundant.

## Method

1. List the tests the diff adds or changes and count them.
2. For each, read the test and the code it exercises, then search for other tests of the same method, endpoint or component.
3. Run the gate. Every cut names the regression and the other test that already catches it, or why no regression is catchable.
4. For every production line the diff adds, check for a non-test caller. A visibility change or export only a test uses is a finding.
5. Aim to cut or merge at least 20% of the tests the diff adds. Under that, make a second pass: for each kept test, name the one-line regression that turns it red and no other test. If you cannot, it is a cut. Report the number either way.

## Severity

A cut or merge is a nit: a redundant test costs maintenance, not correctness. It rises above a nit when the diff's tests would shrink by a third or more. A cut that depends on something only the author knows (a regression they saw, a contract a partner reads) is phrased as a question.

## False Positives to Avoid

- A test at a second layer that guards a different risk (serialization, authorization, a partner format)
- Table-driven examples where each row hits a different branch
- The only test of a branch, however weak; ask for a stronger assertion instead of cutting it
