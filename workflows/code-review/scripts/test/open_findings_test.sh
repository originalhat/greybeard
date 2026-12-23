#!/usr/bin/env bash
# Behavior tests for open-findings.py. Run: bash workflows/code-review/scripts/test/open_findings_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../open-findings.py"
passed=0
failed=0

lines() { local i; for i in $(seq 1 "$1"); do echo "${2:-line} $i"; done; }

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/open-findings-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  RUNS="$GREYBEARD_DATA/output/code-review/app/runs"
  mkdir -p "$RUNS" "$WORK/repo"
  cd "$WORK/repo" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  mkdir -p app/models
  lines 40 thing > app/models/thing.rb
  lines 40 other > app/models/other.rb
  git add -A && git commit -q -m "initial"
  git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b feature
  echo "feature" >> app/models/thing.rb
  git commit -q -am "feature"
  REVIEWED="$(git rev-parse HEAD)"
}

change() { echo "changed" >> "$1"; git commit -q -am "change $1"; }

record() {
  # record <file> <branch> <mode> <findings rows...>; extra sections go in $EXTRA
  local file="$1" branch="$2" mode="$3"; shift 3
  {
    printf '# Review Run — app %s\n\n' "$branch"
    printf '**Repo:** app\n**Branch:** %s\n**HEAD SHA:** %s\n**Mode:** %s\n\n' "$branch" "$REVIEWED" "$mode"
    printf '## Findings\n\n| # | Lens | Finding (one line) | file:line | Outcome | Why |\n|---|------|----|----|----|----|\n'
    printf '%s\n' "$@"
    printf '\n## Tally\n\n✅ 1 passed\n'
    printf '%b' "${EXTRA:-}"
  } > "$RUNS/$file"
}

check() { (cd "$WORK/repo" && python3 "$SCRIPT" app feature) > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { ! grep -qF -- "$1" "$WORK/out" || fail "expected output not to contain [$1]"; }

it() {
  local name="$1"
  EXTRA=""
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

lists_a_kept_finding_with_no_decision_and_no_later_change() {
  record 2026-11-01-feature.md feature plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  check
  assert_out_contains "1 open finding"
  assert_out_contains "double send on retry"
  assert_out_contains "no decision recorded"
  assert_out_contains "exit 1"
}

skips_a_finding_whose_file_a_later_commit_touched() {
  record 2026-11-01-feature.md feature plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  change app/models/other.rb
  check
  assert_out_contains "No open findings"
  assert_out_contains "exit 0"
}

skips_a_finding_with_a_recorded_decision() {
  EXTRA='\n## Decisions\n\n- #1 accepted — retries are idempotent upstream\n'
  record 2026-11-01-feature.md feature plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  check
  assert_out_contains "No open findings"
}

dropped_and_pre_existing_findings_do_not_count() {
  record 2026-11-01-feature.md feature plain \
    '| – | LENS-DROPPED | dropped | app/models/other.rb:6 | dropped (8) | x |' \
    '| – | LENS-OLD | old | app/models/other.rb:7 | pre-existing | x |' \
    '| 2 | LENS-ASK | ask | app/models/other.rb:8 | kept (ask-user) | x |'
  check
  assert_out_contains "LENS-ASK"
  assert_out_lacks "LENS-DROPPED"
  assert_out_lacks "LENS-OLD"
}

lists_an_undecided_nit_as_a_nit() {
  record 2026-11-01-feature.md feature plain \
    '| 1 | LENS-NIT | worker has no perform | app/models/other.rb:5 | demoted to nit | x |' \
    '| 2 | LENS-KEPT-NIT | stray blank line | app/models/other.rb:9 | kept (nit) | x |'
  check
  assert_out_contains "2 open findings"
  assert_out_contains "LENS-NIT"
  assert_out_contains "LENS-KEPT-NIT"
  assert_out_contains "nit, no decision recorded"
  assert_out_contains "exit 1"
}

a_nit_left_with_a_decision_is_not_listed() {
  EXTRA='\n## Decisions\n\n- #1 left by agent — names the queue, not the flag\n'
  record 2026-11-01-feature.md feature plain \
    '| 1 | LENS-NIT | rename the query key | app/models/other.rb:5 | demoted to nit | x |'
  check
  assert_out_contains "No open findings"
}

a_nit_whose_file_a_later_commit_touched_is_not_listed() {
  record 2026-11-01-feature.md feature plain \
    '| 1 | LENS-NIT | stale comment | app/models/other.rb:5 | demoted to nit | x |'
  change app/models/other.rb
  check
  assert_out_contains "No open findings"
}

names_a_data_check_that_never_ran() {
  EXTRA='\n## Falsifiers\n\n- #1: every closed visit has a report — pending console check (production)\n'
  record 2026-11-01-feature.md feature plain \
    '| 1 | DOMAIN-KNOWLEDGE | report missing | app/models/other.rb:5 | kept | x |'
  check
  assert_out_contains "data check never run"
}

a_data_check_with_a_result_is_not_pending() {
  EXTRA='\n## Falsifiers\n\n- #1: every closed visit has a report — pending console check (production); result: 0 rows → kept\n'
  record 2026-11-01-feature.md feature plain \
    '| 1 | DOMAIN-KNOWLEDGE | report missing | app/models/other.rb:5 | kept | x |'
  check
  assert_out_contains "no decision recorded"
  assert_out_lacks "data check never run"
}

names_an_interactive_finding_that_was_never_posted() {
  EXTRA='\n## Interactive\n\n- #2 posted — https://github.com/acme/app/pull/7#discussion_r1\n- #3 dropped by user — not reachable\n'
  record 2026-11-01-feature.md feature interactive \
    '| 1 | LENS-UNPOSTED | never posted | app/models/other.rb:5 | kept | x |' \
    '| 2 | LENS-POSTED | posted | app/models/other.rb:6 | kept | x |' \
    '| 3 | LENS-USERDROP | dropped | app/models/other.rb:7 | kept | x |'
  check
  assert_out_contains "LENS-UNPOSTED"
  assert_out_contains "not posted to the author"
  assert_out_lacks "LENS-POSTED"
  assert_out_lacks "LENS-USERDROP"
}

lists_a_finding_raised_in_two_rounds_once() {
  record 2026-11-01-feature.md feature plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  record 2026-11-01-feature-2.md feature plain \
    '| 3 | IDEMPOTENCY | double send on retry, again | app/models/other.rb:9 | kept | x |'
  check
  assert_out_contains "1 open finding"
  assert_out_contains "again"
}

a_decision_in_any_round_closes_the_finding() {
  EXTRA='\n## Decisions\n\n- #1 follow-up ENG-99 — retry dedupe ticket\n'
  record 2026-11-01-feature.md feature plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  EXTRA=''
  record 2026-11-01-feature-2.md feature plain \
    '| 3 | IDEMPOTENCY | double send on retry, again | app/models/other.rb:9 | kept | x |'
  check
  assert_out_contains "No open findings"
}

a_later_round_that_drops_the_finding_closes_it() {
  record 2026-11-01-feature.md feature plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  record 2026-11-01-feature-2.md feature plain \
    '| – | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | dropped (8b) | upstream dedupes |'
  check
  assert_out_contains "No open findings"
}

ignores_other_branches() {
  record 2026-11-01-other.md other-branch plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  check
  assert_out_contains "exit 2"
  assert_out_contains "No run record"
}

matches_a_branch_field_with_a_trailing_note() {
  record 2026-11-01-feature.md "feature (renamed from old-feature; earlier rounds are filed under that name)" plain \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  check
  assert_out_contains "1 open finding"
}

skips_kept_rows_without_a_finding_number() {
  record 2026-11-01-feature.md feature plain \
    '| – | PR-RISK | Verdict SELF-MERGE | n/a | kept | x |' \
    '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:5 | kept | x |'
  check
  assert_out_lacks "PR-RISK"
  assert_out_contains "1 open finding"
}

it "lists a kept finding with no decision and no later change" lists_a_kept_finding_with_no_decision_and_no_later_change
it "skips a finding whose file a later commit touched" skips_a_finding_whose_file_a_later_commit_touched
it "skips a finding with a recorded decision" skips_a_finding_with_a_recorded_decision
it "dropped and pre-existing findings do not count" dropped_and_pre_existing_findings_do_not_count
it "lists an undecided nit as a nit" lists_an_undecided_nit_as_a_nit
it "a nit left with a decision is not listed" a_nit_left_with_a_decision_is_not_listed
it "a nit whose file a later commit touched is not listed" a_nit_whose_file_a_later_commit_touched_is_not_listed
it "names a data check that never ran" names_a_data_check_that_never_ran
it "a data check with a result is not pending" a_data_check_with_a_result_is_not_pending
it "names an interactive finding that was never posted" names_an_interactive_finding_that_was_never_posted
it "lists a finding raised in two rounds once" lists_a_finding_raised_in_two_rounds_once
it "a decision in any round closes the finding" a_decision_in_any_round_closes_the_finding
it "a later round that drops the finding closes it" a_later_round_that_drops_the_finding_closes_it
it "ignores other branches" ignores_other_branches
it "matches a branch field with a trailing note" matches_a_branch_field_with_a_trailing_note
it "skips kept rows without a finding number" skips_kept_rows_without_a_finding_number

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
