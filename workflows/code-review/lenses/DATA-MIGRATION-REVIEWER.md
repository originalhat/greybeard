# Data Migration Reviewer

Detect migrations that lose data, lock production, or fail on the data production already holds. Sort every operation that runs on deploy (`up`, `change`, raw SQL bodies; not `down`) into one class below.

## Destructive (a numbered failure until every precondition holds)

- Drops: `remove_column`, `remove_reference`, `remove_timestamps`, `drop_table`, `DROP COLUMN`, `TRUNCATE`
- Modifications: `change_column` (type, precision, limit), `change_column_null ..., false`, `rename_column`, `rename_table`, `ALTER COLUMN ... TYPE`. A rename breaks every reader of the old name: the old code still running during deploy, and anything that reads the table directly (a warehouse, a CDC stream, another service).
- Data writes that change or remove values that existed before this migration: `update_all`, `delete_all`, `UPDATE` or `DELETE` in SQL, an enum value removed or remapped. A backfill that only fills a column this same migration added overwrites nothing; sort it as big table.
- Any destructive operation inside a safety override (`safety_assured` or the repo's equivalent): the author turned a check off, so read what is inside it.

Before merge, a destructive operation needs:

1. **What is lost, said in the PR**, with a reason you can verify: grep the column on `origin/main` across this repo and the clones under `$GREYBEARD_DATA/sources/`. A reader that still exists is its own failure.
2. **Two deploys for a drop or rename.** The code already ignores the column (`ignored_columns` or no reader) on `origin/main` before the migration ships. A drop and the change that stops reading it in one PR is a failure.
3. **Expand-contract for a type change or rename:** add the new column, backfill in batches, move readers, then drop.
4. **A backup or proof the data is empty:** a named snapshot or copy table, or how the PR checked the column is empty in production.
5. **Schema and data in separate migrations.**

## Big Table (ask for the row count)

- `add_index` without a concurrent build, `add_foreign_key` validated in the same step, a new `NOT NULL` or `CHECK` on existing rows, a backfill without batches and a stated run time. These take locks or scan the table while the deploy waits. Name the table and ask how many rows production has. A backfill that rewrites existing values is destructive.

## Additive (passes)

- `create_table`, nullable `add_column`, `add_column` with a constant default, concurrent `add_index`, nullable `add_reference`, a foreign key added unvalidated, an enum value appended, `change_column_null ..., true`, `change_column_default` (new rows only; say which callers relied on the old default), `remove_index` (holds no data; non-concurrent on a big table is big table).

## Existing Data

- A new NOT NULL column with no default or backfill
- A computed field made a stored column without populating existing rows
- A unique, foreign key or check constraint that existing rows already violate (orphans, duplicates)
- Code that reads a column before the migration that adds it has run, or removes the code that computed a value now stored

## What to Check

1. Every operation that runs on deploy is in exactly one class above.
2. Every destructive operation meets the preconditions, or the finding names the missing ones.
3. Every new constraint is satisfied by existing data; if the code cannot tell, ask for a read-only count.
4. Deploy order works: schema before the code that reads it, code stops reading before the drop.

## Severity

- **CRITICAL**: data lost with no backup, or a migration that fails on production data
- **HIGH**: a destructive operation missing a precondition; a lock on a large table during deploy
- **MEDIUM**: inconsistent data that needs a manual fix

`review-fix` never auto-applies a fix to a destructive or big-table finding. Splitting a drop over two deploys or adding a backup is the author's call.

## False Positives to Avoid

- New tables (no existing data)
- Nullable columns and columns with a safe default
- `down` methods, which run only on rollback
- Values computed at runtime (no migration needed)
