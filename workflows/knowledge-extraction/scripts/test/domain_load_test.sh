#!/usr/bin/env bash
# Behavior tests for domain-load.py. Run: bash workflows/knowledge-extraction/scripts/test/domain_load_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../domain-load.py"
passed=0
failed=0

change() {
  local author="$1" day="$2" f
  shift 2
  for f in "$@"; do
    mkdir -p "$(dirname "$f")"
    echo "$author $day $RANDOM" >> "$f"
  done
  git add -A
  commit_as "$author" "$day" commit -q -m "change"
  git update-ref refs/remotes/origin/main HEAD
}

commit_as() {
  local author="$1" day="$2"
  shift 2
  GIT_AUTHOR_DATE="${day}T12:00:00" GIT_COMMITTER_DATE="${day}T12:00:00" \
    git -c user.name="$author" -c user.email="$author@example.com" "$@"
}

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/domain-load-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  SRC="$GREYBEARD_DATA/sources/app"
  KB="$GREYBEARD_DATA/output/knowledge-extraction/app"
  mkdir -p "$SRC" "$KB/domains"

  cat > "$KB/domains/billing.md" <<'EOF'
# Domain: Billing

## Key Business Rules

### Rule: invoice-total
**Location:** [`app/models/invoice.rb:L5-L7`](../../sources/app/app/models/invoice.rb) (`Invoice#total`)

### Rule: charges-and-refunds
**Location:** `app/services/billing/charge.rb`, `app/services/billing/refund.rb`
EOF

  cat > "$KB/domains/scheduling.md" <<'EOF'
# Domain: Scheduling

## Key Business Rules

### Rule: no-double-booking
**Location:** `app/models/appointment.rb:12` (`Appointment#overlaps?`)

### Rule: calendar-week
**Location:** `client/src/Calendar/`
EOF

  cd "$SRC" || exit 1
  git init -q -b main
  git config commit.gpgsign false
  change ada 2026-01-15 app/models/invoice.rb app/services/billing/charge.rb app/services/billing/refund.rb \
    app/models/appointment.rb client/src/Calendar/Week.tsx README.md
}

load() { python3 "$SCRIPT" app --since 2026-03-01 "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }

steady_history() {
  local month
  for month in 02 03 04 05; do
    change ada "2026-$month-10" app/models/invoice.rb
    change ada "2026-$month-11" app/services/billing/charge.rb
  done
}

pending_change() {
  local author="$1" f
  shift
  git checkout -q -b feature
  for f in "$@"; do
    mkdir -p "$(dirname "$f")"
    echo "$author pending" >> "$f"
  done
  git add -A
  commit_as "$author" 2026-07-01 commit -q -m "pending"
  git checkout -q main
}

gauge() { python3 "$SCRIPT" app --change feature "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}

assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { grep -qF -- "$1" "$WORK/out" && fail "expected output not to contain [$1]"; true; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

counts_changes_authors_and_active_domains_by_month() {
  change ada 2026-03-02 app/models/invoice.rb
  change bob 2026-03-09 app/services/billing/refund.rb
  change ada 2026-03-16 app/services/billing/charge.rb
  change cy 2026-04-06 app/models/appointment.rb
  load
  assert_out_contains "origin/main from 2026-03-01 to 2026-04-06: 4 changes by 3 authors."
  assert_out_contains "| 2026-03 | 3 | 2 | 1 |"
  assert_out_contains "| 2026-04 | 1 | 1 | 0 |"
  assert_out_contains "| 2026-03 | billing | 3 | 2 | 100% | |"
  assert_out_lacks "| 2026-04 | scheduling"
  assert_out_contains "exit 0"
}

includes_changes_made_on_the_since_day() {
  change ada 2026-03-01 app/models/invoice.rb
  load
  assert_out_contains "origin/main from 2026-03-01 to 2026-03-01: 1 change by 1 author."
}

counts_a_test_toward_the_domain_of_the_file_it_tests() {
  change ada 2026-03-02 spec/models/invoice_spec.rb
  change ada 2026-03-03 app/services/billing/spec/charge_spec.rb
  change ada 2026-03-04 client/src/Calendar/Week.test.tsx
  change ada 2026-03-05 spec/services/billing/refund_spec.rb
  load
  assert_out_contains "Files matched to a domain: 100% by record, 0% by directory, 0% unmatched."
  assert_out_contains "| 2026-03 | billing | 3 | 1 | 100% | |"
}

counts_an_unrecorded_file_toward_the_domain_its_directory_belongs_to() {
  change ada 2026-03-02 app/services/billing/proration.rb
  change ada 2026-03-03 app/services/billing/proration.rb
  change ada 2026-03-04 app/services/billing/proration.rb
  change ada 2026-03-05 app/models/mixed_directory.rb
  load
  assert_out_contains "Files matched to a domain: 0% by record, 75% by directory, 25% unmatched."
  assert_out_contains "| 2026-03 | billing | 3 | 1 | 100% | |"
}

counts_a_change_toward_each_domain_holding_a_quarter_of_its_files() {
  local day
  for day in 02 03 04; do
    change ada "2026-03-$day" app/models/invoice.rb app/models/appointment.rb
  done
  for day in 06 07 08; do
    change ada "2026-04-$day" app/models/invoice.rb app/services/billing/charge.rb app/services/billing/refund.rb \
      spec/models/invoice_spec.rb app/models/appointment.rb
  done
  load
  assert_out_contains "| 2026-03 | billing | 3 |"
  assert_out_contains "| 2026-03 | scheduling | 3 |"
  assert_out_contains "| 2026-04 | billing | 3 |"
  assert_out_lacks "| 2026-04 | scheduling"
}

lists_directories_that_first_appear_in_the_window() {
  change ada 2026-03-02 client/src/Fax/List.tsx client/src/Fax/parts/Row.tsx spec/fax/list_spec.rb \
    app/models/fax.rb client/src/Calendar/Day.tsx
  change ada 2026-04-02 client/src/Fax/Detail.tsx
  load
  assert_out_contains "- 2026-03: client/src/Fax"
  assert_out_lacks "client/src/Fax/parts"
  assert_out_lacks "spec/fax"
  assert_out_lacks ": client/src/Calendar"
  assert_out_lacks "- 2026-04:"
  assert_out_contains "| 2026-03 | 1 | 1 | 0 | 1 | 4 |"
  assert_out_contains "| 2026-04 | 1 | 1 | 0 | 0 | 1 |"
}

does_not_let_a_broad_directory_mention_claim_other_domains_files() {
  printf '\nInvoices sit with the other models in `app/models/`.\n' >> "$KB/domains/billing.md"
  change ada 2026-03-02 app/models/appointment.rb
  change ada 2026-03-03 app/models/appointment.rb
  change ada 2026-03-04 app/models/appointment.rb
  load
  assert_out_contains "| 2026-03 | scheduling | 3 |"
  assert_out_lacks "| 2026-03 | billing"
}

leaves_docs_assets_and_tooling_out_of_new_surface() {
  change ada 2026-03-02 .tooling/hooks/config.yml docs/guides/setup.md public/images/promo/banner.png \
    app/services/notices/README.md
  load
  assert_out_lacks "## New directories"
  assert_out_contains "| 2026-03 | 1 | 1 | 0 | 0 | 0 |"
}

marks_a_domain_crowded_when_many_authors_share_the_work() {
  change ada 2026-03-02 app/models/invoice.rb
  change bob 2026-03-03 app/services/billing/charge.rb
  change cy 2026-03-04 app/services/billing/refund.rb
  change di 2026-03-05 app/models/invoice.rb
  load
  assert_out_contains "| 2026-03 | billing | 4 | 4 | 50% | crowded |"
}

marks_a_domain_concentrated_when_two_authors_do_most_of_it() {
  local day
  for day in 02 03 04 05 06 09 10 11; do
    change ada "2026-03-$day" app/models/invoice.rb
  done
  change bob 2026-03-12 app/services/billing/charge.rb
  change cy 2026-03-13 app/services/billing/refund.rb
  load
  assert_out_contains "| 2026-03 | billing | 10 | 3 | 90% | concentrated |"
}

counts_changes_to_a_file_another_author_changed_in_the_two_weeks_before() {
  change ada 2026-03-02 app/models/invoice.rb
  change bob 2026-03-05 app/models/invoice.rb
  change bob 2026-03-06 app/models/invoice.rb
  change cy 2026-03-30 app/models/invoice.rb
  load
  assert_out_contains "| 2026-03 | 4 | 3 | 1 | 0 | 0 | 25% |"
}

leaves_bot_changes_out() {
  change "dependabot[bot]" 2026-03-02 app/models/invoice.rb
  change ada 2026-03-03 app/models/invoice.rb
  load
  assert_out_contains "1 change by 1 author."
  assert_out_contains "Left out: 1 change by bots."
}

ignores_lockfiles_schema_dumps_and_vendored_code() {
  change ada 2026-03-02 app/models/invoice.rb Gemfile.lock db/schema.rb vendor/lib/thing.rb client/yarn.lock
  load
  assert_out_contains "Files matched to a domain: 100% by record, 0% by directory, 0% unmatched."
  assert_out_lacks "- 2026-03: vendor"
}

counts_a_merged_branch_as_one_change() {
  git checkout -q -b feature
  echo one >> app/models/invoice.rb && git add -A && commit_as bob 2026-03-02 commit -q -m "one"
  echo two >> app/services/billing/charge.rb && git add -A && commit_as bob 2026-03-03 commit -q -m "two"
  git checkout -q main
  commit_as ada 2026-03-04 merge -q --no-ff -m "merge feature" feature
  git update-ref refs/remotes/origin/main HEAD
  load
  assert_out_contains "origin/main from 2026-03-01 to 2026-03-04: 1 change by 1 author."
  assert_out_contains "Files matched to a domain: 100% by record"
}

draws_each_measure_as_a_bar_against_its_limit() {
  steady_history
  change ada 2026-06-10 app/models/invoice.rb
  change ada 2026-06-20 app/services/billing/charge.rb
  change bob 2026-06-30 app/services/billing/refund.rb
  pending_change cy app/models/invoice.rb client/src/Fax/List.tsx
  gauge
  assert_out_contains "Saturation · app · 30 days to 2026-06-30, with this change"
  assert_out_contains "Each bar fills to its limit at │: 1.5x the usual 30 days over the 120 days before. ┊ marks the usual."
  assert_out_contains "changes          ████████████┊███████│███████       4 / 3    usual 2     over, crossed by this change"
  assert_out_contains "active domains   ┊███████████████████│              1 / 1    usual 0     at limit"
  assert_out_contains "new directories  ┊█████████░░░░░░░░░░│              1 / 2    usual 0     +1 from this change"
  assert_out_contains "billing          ████████████┊███████│███████       4 / 3    usual 2     over, crossed by this change · 3 authors, one new with this change"
  assert_out_contains "Over the limit: changes, billing."
  assert_out_contains "exit 0"
}

says_over_without_blaming_a_change_that_arrives_after_the_limit_was_passed() {
  steady_history
  local day
  for day in 10 11 12 13 14; do
    change ada "2026-06-$day" app/models/invoice.rb
  done
  pending_change ada app/models/invoice.rb
  gauge
  assert_out_contains "6 / 3    usual 2     over · 1 author"
  assert_out_lacks "crossed by this change"
}

says_when_every_measure_is_within_its_limit() {
  steady_history
  change ada 2026-06-10 app/models/appointment.rb
  pending_change ada app/models/appointment.rb
  gauge
  assert_out_contains "scheduling       ┊████████████░░░░░░░│              2 / 3    usual 0     1 author"
  assert_out_contains "Within every limit."
}

marks_a_domain_this_change_makes_crowded() {
  steady_history
  change ada 2026-06-10 app/models/invoice.rb
  change bob 2026-06-11 app/models/invoice.rb
  change cy 2026-06-12 app/models/invoice.rb
  pending_change di app/models/invoice.rb
  gauge
  assert_out_contains "4 authors, one new with this change, crowded"
}

says_when_the_change_matches_no_recorded_domain() {
  steady_history
  change ada 2026-06-10 app/models/invoice.rb
  pending_change ada lib/tasks/cleanup.rake
  gauge
  assert_out_contains "This change matches no recorded domain."
  assert_out_contains "changes   "
}

gives_no_limits_without_a_full_earlier_window() {
  change ada 2026-02-01 app/models/invoice.rb
  pending_change ada app/models/invoice.rb
  gauge
  assert_out_contains "No limits yet: origin/main has no full 30 days of history before this window."
  assert_out_lacks "│"
  assert_out_lacks "┊"
  assert_out_contains "exit 0"
}

pin_limits() {
  mkdir -p "$GREYBEARD_DATA/overlays/saturation"
  cat > "$GREYBEARD_DATA/overlays/saturation/app.json"
}

a_busy_month_with_a_pending_change() {
  steady_history
  change ada 2026-06-10 app/models/invoice.rb
  change ada 2026-06-20 app/services/billing/charge.rb
  change bob 2026-06-30 app/services/billing/refund.rb
  pending_change cy app/models/invoice.rb client/src/Fax/List.tsx
}

draws_a_pinned_limit_and_marks_the_usual_pace_on_the_bar() {
  a_busy_month_with_a_pending_change
  pin_limits <<'JSON'
{ "basis": "the calm spring", "app": { "changes": 8 }, "domains": { "billing": 2 } }
JSON
  gauge
  assert_out_contains "Each bar fills to its limit at │, pinned from the calm spring. A row marked rolling uses 1.5x the usual. ┊ marks the usual 30 days over the 120 days before."
  assert_out_contains "changes          ████┊█████░░░░░░░░░░│              4 / 8    usual 2"
  assert_out_contains "billing          ███████████████████┊│██████████    4 / 2    usual 2     over · 3 authors, one new with this change"
  assert_out_contains "1 / 1    usual 0     at limit · rolling limit"
  assert_out_contains "1 / 2    usual 0     rolling limit · +1 from this change"
  assert_out_contains "Over the limit: billing."
  assert_out_lacks "Usual pace is past"
}

says_when_the_usual_pace_has_drifted_past_a_pinned_limit() {
  a_busy_month_with_a_pending_change
  pin_limits <<'JSON'
{ "basis": "a quieter year", "app": { "changes": 1 }, "domains": {} }
JSON
  gauge
  assert_out_contains "changes          ████████████████████│█████████┊    4 / 1    usual 2     over"
  assert_out_contains "Usual pace is past the pinned limit: changes."
}

puts_the_usual_mark_past_the_limit_whenever_the_usual_is_over_it() {
  local n
  for n in $(seq 1 42); do
    change ada 2026-02-20 app/models/invoice.rb
  done
  change ada 2026-04-05 app/models/invoice.rb
  pending_change ada app/models/invoice.rb
  pin_limits <<'JSON'
{ "basis": "a little less than usual", "app": { "changes": 41 }, "domains": {} }
JSON
  gauge
  assert_out_contains "changes          █░░░░░░░░░░░░░░░░░░░│┊             2 / 41   usual 42"
  assert_out_contains "Usual pace is past the pinned limit: changes."
}

draws_pinned_limits_even_without_an_earlier_window() {
  change ada 2026-02-01 app/models/invoice.rb
  pending_change ada app/models/invoice.rb
  pin_limits <<'JSON'
{ "basis": "a guess", "app": { "changes": 6 }, "domains": {} }
JSON
  gauge
  assert_out_contains "changes          ██████████░░░░░░░░░░│              3 / 6"
  assert_out_lacks "┊"
  assert_out_contains "exit 0"
}

proposes_limits_from_a_chosen_period() {
  steady_history
  change ada 2026-06-10 app/models/invoice.rb
  python3 "$SCRIPT" app --propose-limits 2026-02-01..2026-05-31 > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"
  assert_out_contains '"basis": "1.5x the median 30 days from 2026-02-01 to 2026-05-31 (4 windows)"'
  assert_out_contains '"changes": 3'
  assert_out_contains '"active domains": 1'
  assert_out_contains '"new directories": 2'
  assert_out_contains '"billing": 3'
  assert_out_contains '"scheduling": 3'
  assert_out_contains "exit 0"
}

draws_the_gauge_from_limits_it_proposed() {
  a_busy_month_with_a_pending_change
  python3 "$SCRIPT" app --propose-limits 2026-02-01..2026-05-31 | pin_limits
  gauge
  assert_out_contains "pinned from 1.5x the median 30 days from 2026-02-01 to 2026-05-31 (4 windows)."
  assert_out_contains "4 / 3    usual 2     over, crossed by this change"
  assert_out_lacks "rolling limit"
}

says_so_when_the_period_holds_no_full_window() {
  python3 "$SCRIPT" app --propose-limits 2026-03-01..2026-03-10 > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"
  assert_out_contains "No full 30 days between 2026-03-01 and 2026-03-10."
  assert_out_contains "exit 1"
}

says_so_when_the_change_ref_has_nothing_new() {
  steady_history
  python3 "$SCRIPT" app --change origin/main > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"
  assert_out_contains "origin/main has no changes against origin/main."
  assert_out_contains "exit 0"
}

says_so_when_the_change_ref_is_missing() {
  steady_history
  gauge
  assert_out_contains "No feature in $SRC."
  assert_out_contains "exit 1"
}

says_so_when_nothing_changed_in_the_window() {
  python3 "$SCRIPT" app --since 2027-01-01 > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"
  assert_out_contains "No changes on origin/main since 2027-01-01."
  assert_out_contains "exit 0"
}

says_so_when_the_repo_has_no_knowledge_base() {
  python3 "$SCRIPT" other_repo > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"
  assert_out_contains "No knowledge base for other_repo"
  assert_out_contains "exit 0"
}

says_so_when_the_checkout_lacks_the_ref() {
  load --ref origin/missing
  assert_out_contains "No origin/missing in $SRC."
  assert_out_contains "exit 1"
}

it "counts changes, authors and active domains by month" counts_changes_authors_and_active_domains_by_month
it "includes changes made on the --since day" includes_changes_made_on_the_since_day
it "counts a test toward the domain of the file it tests" counts_a_test_toward_the_domain_of_the_file_it_tests
it "counts an unrecorded file toward the domain its directory belongs to" counts_an_unrecorded_file_toward_the_domain_its_directory_belongs_to
it "counts a change toward each domain holding a quarter of its files" counts_a_change_toward_each_domain_holding_a_quarter_of_its_files
it "lists directories that first appear in the window, top-most only, without test directories" lists_directories_that_first_appear_in_the_window
it "does not let a broad directory mention claim other domains' files" does_not_let_a_broad_directory_mention_claim_other_domains_files
it "leaves docs, assets and tooling out of new surface" leaves_docs_assets_and_tooling_out_of_new_surface
it "marks a domain crowded when many authors share the work" marks_a_domain_crowded_when_many_authors_share_the_work
it "marks a domain concentrated when two authors do most of it" marks_a_domain_concentrated_when_two_authors_do_most_of_it
it "counts changes to a file another author changed in the two weeks before" counts_changes_to_a_file_another_author_changed_in_the_two_weeks_before
it "leaves bot changes out" leaves_bot_changes_out
it "ignores lockfiles, schema dumps and vendored code" ignores_lockfiles_schema_dumps_and_vendored_code
it "counts a merged branch as one change" counts_a_merged_branch_as_one_change
it "draws each measure as a bar against its limit" draws_each_measure_as_a_bar_against_its_limit
it "says over without blaming a change that arrives after the limit was passed" says_over_without_blaming_a_change_that_arrives_after_the_limit_was_passed
it "says when every measure is within its limit" says_when_every_measure_is_within_its_limit
it "marks a domain this change makes crowded" marks_a_domain_this_change_makes_crowded
it "says when the change matches no recorded domain" says_when_the_change_matches_no_recorded_domain
it "gives no limits without a full earlier window" gives_no_limits_without_a_full_earlier_window
it "draws a pinned limit and marks the usual pace on the bar" draws_a_pinned_limit_and_marks_the_usual_pace_on_the_bar
it "says when the usual pace has drifted past a pinned limit" says_when_the_usual_pace_has_drifted_past_a_pinned_limit
it "puts the usual mark past the limit whenever the usual is over it" puts_the_usual_mark_past_the_limit_whenever_the_usual_is_over_it
it "draws pinned limits even without an earlier window" draws_pinned_limits_even_without_an_earlier_window
it "proposes limits from a chosen period" proposes_limits_from_a_chosen_period
it "draws the gauge from limits it proposed" draws_the_gauge_from_limits_it_proposed
it "says so when the period holds no full window" says_so_when_the_period_holds_no_full_window
it "says so when the change ref has nothing new" says_so_when_the_change_ref_has_nothing_new
it "says so when the change ref is missing" says_so_when_the_change_ref_is_missing
it "says so when nothing changed in the window" says_so_when_nothing_changed_in_the_window
it "says so when the repo has no knowledge base" says_so_when_the_repo_has_no_knowledge_base
it "says so when the checkout lacks the ref" says_so_when_the_checkout_lacks_the_ref

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
