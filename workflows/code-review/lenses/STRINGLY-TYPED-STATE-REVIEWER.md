# Stringly-Typed State Reviewer

Find state the code stores as prose and reads back: a count recovered from log lines, a reason recovered from a user-facing sentence, a record found by a name staff can edit. The next wording change, rename or edit breaks behavior and raises no error.

## Rule

Anything code will read back later is stored as a column, an enum or a typed value. It is never recovered from log lines, display copy, a name or title, or a free-text description.

## What to Flag

### Parsed text
- A regex, `match`, `include?`, `start_with?`, `split`, `partition` or `=~` applied to an error message, a reason, a log or audit line, a notice, or a description to decide what to do next
- A retry or attempt count derived by scanning stored log lines
- A reason or cause recovered from the sentence shown to the user
- A string constant re-declared in a second file so a reader can match what a writer wrote
- Exception handling that compares `e.message` to a class name or sentence instead of rescuing the class

### Identity by editable text
- A record found by `name:`, `title:`, `label:` or a description that a user or staff member can edit
- An actor, owner or author appended to a text field (`"#{text} - #{author}"`) and split back out
- A person's email or name used to decide routing or ownership

### One field, two meanings
- A column that holds an id for some rows and a display name for others, told apart by string comparison
- A boolean or nullable that means two things, split by a second column
- A timestamp such as `updated_at` doubling as "last activity", so writes must bypass callbacks to keep it right

### Text as storage
- Data spliced into an editable description or body by string surgery
- Vendor flat-file rows or rendered markup parsed back to rebuild state the code already had as data

## How to Check

1. Grep the added lines for `match`, `=~`, `include?`, `start_with?`, `split`, `partition`, `scan`, `gsub` whose receiver is a message, reason, log, notice, name, title, description or body.
2. For each hit, find the **writer** of that text. Writer and reader in different files, with the wording typed in both, is the finding.
3. Ask: if someone rewords the message, renames the record, or edits the description, what stops working, and does anything raise?

## Severity

- **HIGH**: the silent break changes retries, routing, billing, messaging, or which record is acted on
- **MEDIUM**: the silent break changes what staff see
- **LOW / nit**: the text is parsed once, behind one shared constant with a round-trip spec that writes then reads it. A constant plus a round-trip spec is the fallback when a column is not possible; say what a column would take

## Patterns

```ruby
# BAD: the count lives in the log text
attempts = audit_log.lines.count { |l| l.include?("retry scheduled") }

# BAD: the reader matches wording the writer is free to change
cause = message =~ /undelivered/ ? :undelivered : :unknown

# BAD: found by a name staff can edit
Task.find_by(name: "Prep chart")

# GOOD: stored as data
attempts = run.attempts
cause = fax.failure_cause   # enum, set where the failure happens
Task.find_by(kind: :prep_chart)
```

## False Positives to Avoid

- Parsing text from a system the code does not control (a vendor's response) at the boundary, once, into a typed value
- Matching on a stable machine code or an exception class
- Search and filter features over display text
- Data migrations and one-off scripts that read legacy text, when the diff stores typed data going forward
