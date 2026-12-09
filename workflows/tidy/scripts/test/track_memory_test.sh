#!/usr/bin/env bash
# Behavior tests for track-memory.sh. Run: bash workflows/tidy/scripts/test/track_memory_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../track-memory.sh"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/track-memory-test.XXXXXX")" || exit 1
  export CLAUDE_CONFIG_DIR="$WORK/claude"
  CHECKOUT="/Users/someone/workspace/care_platform"
  MEM="$CLAUDE_CONFIG_DIR/projects/-Users-someone-workspace-care-platform/memory"
  mkdir -p "$MEM"
}

note() {
  local dir="$1" name="$2" body="$3"
  mkdir -p "$dir"
  printf -- '---\nname: %s\n---\n\n%s\n' "${name%.md}" "$body" > "$dir/$name"
}
run() { "$SCRIPT" "$@" > "$WORK/out" 2> "$WORK/err"; echo $? > "$WORK/code"; }
listed() { local path; while IFS=$'\t' read -r path _; do basename "$path"; done < "$WORK/out"; }
reasons_for() { awk -F'\t' -v n="$1" '{ k = $1; sub(/.*\//, "", k); if (k == n) print $2 }' "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      out | /' "$WORK/out"
  sed 's/^/      err | /' "$WORK/err"
  exit 1
}
assert_eq() { [ "$1" = "$2" ] || fail "expected [$2], got [$1]"; }
assert_listed() { local names; names="$(listed)"; grep -qx -- "$1" <<< "$names" || fail "expected $1 to be listed"; }
assert_not_listed() { local names; names="$(listed)"; ! grep -qx -- "$1" <<< "$names" || fail "expected $1 not to be listed"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

finds_a_note_named_for_the_ticket() {
  note "$MEM" project_prod_2387_invite_adults.md "Invite flag still off."
  run --checkout "$CHECKOUT" --ticket PROD-2387
  assert_eq "$(cat "$WORK/code")" 0
  assert_listed project_prod_2387_invite_adults.md
  assert_eq "$(reasons_for project_prod_2387_invite_adults.md)" "ticket"
}

finds_a_note_that_names_the_ticket_only_in_its_body() {
  note "$MEM" reference_sidekiq_dev.md "Learned on PROD-2387: local Sidekiq isn't running."
  run --checkout "$CHECKOUT" --ticket prod-2387
  assert_listed reference_sidekiq_dev.md
}

ignores_a_ticket_number_that_only_shares_a_prefix() {
  note "$MEM" project_prod_23870_other.md "PROD-23870 is a different ticket."
  note "$MEM" project_prod_238_old.md "PROD-238 too."
  run --checkout "$CHECKOUT" --ticket PROD-2387
  assert_eq "$(wc -l < "$WORK/out" | tr -d ' ')" 0
}

finds_a_note_that_mentions_the_branch() {
  note "$MEM" reference_restack.md "Rebased d/prod-2387-onboarding-invite-adults onto main."
  run --checkout "$CHECKOUT" --branch d/prod-2387-onboarding-invite-adults
  assert_listed reference_restack.md
  assert_eq "$(reasons_for reference_restack.md)" "branch"
}

finds_notes_changed_since_the_track_started_and_skips_older_ones() {
  note "$MEM" reference_new.md "Something learned this week."
  note "$MEM" reference_old.md "Something learned last year."
  touch -t 202501010000 "$MEM/reference_old.md"
  touch -t 202612050900 "$MEM/reference_new.md"
  run --checkout "$CHECKOUT" --since 2026-12-01T00:00:00
  assert_listed reference_new.md
  assert_not_listed reference_old.md
  assert_eq "$(reasons_for reference_new.md)" "changed"
}

joins_every_reason_a_note_matched() {
  note "$MEM" project_prod_2387_stack.md "Branch d/prod-2387-x."
  run --checkout "$CHECKOUT" --ticket PROD-2387 --branch d/prod-2387-x
  assert_eq "$(reasons_for project_prod_2387_stack.md)" "ticket,branch"
}

searches_subfolder_and_sibling_worktree_memory() {
  note "$CLAUDE_CONFIG_DIR/projects/-Users-someone-workspace-care-platform-client/memory" feedback_yarn.md "PROD-2387: use yarn."
  note "$CLAUDE_CONFIG_DIR/projects/-Users-someone-workspace-care-platform-2387/memory" project_wt.md "PROD-2387 worktree."
  note "$CLAUDE_CONFIG_DIR/projects/-Users-someone-workspace-origami-claims/memory" project_oc.md "PROD-2387 in OC."
  run --checkout "$CHECKOUT" --ticket PROD-2387
  assert_listed feedback_yarn.md
  assert_listed project_wt.md
  assert_not_listed project_oc.md
}

prints_absolute_paths() {
  note "$MEM" project_prod_2387.md "x"
  run --checkout "$CHECKOUT" --ticket PROD-2387
  assert_eq "$(cut -f1 "$WORK/out")" "$MEM/project_prod_2387.md"
}

never_lists_the_index() {
  note "$MEM" project_prod_2387.md "x"
  printf -- '- [PROD-2387](project_prod_2387.md) — x\n' > "$MEM/MEMORY.md"
  run --checkout "$CHECKOUT" --ticket PROD-2387
  assert_not_listed MEMORY.md
  assert_listed project_prod_2387.md
}

prints_nothing_when_the_repo_has_no_memory() {
  run --checkout /Users/someone/workspace/never_opened --ticket PROD-2387
  assert_eq "$(cat "$WORK/code")" 0
  assert_eq "$(wc -c < "$WORK/out" | tr -d ' ')" 0
}

refuses_a_call_with_nothing_to_match_on() {
  run --checkout "$CHECKOUT"
  assert_eq "$(cat "$WORK/code")" 2
}

refuses_a_call_without_a_checkout() {
  run --ticket PROD-2387
  assert_eq "$(cat "$WORK/code")" 2
}

it "finds a note named for the ticket" finds_a_note_named_for_the_ticket
it "finds a note that names the ticket only in its body" finds_a_note_that_names_the_ticket_only_in_its_body
it "ignores a ticket number that only shares a prefix" ignores_a_ticket_number_that_only_shares_a_prefix
it "finds a note that mentions the branch" finds_a_note_that_mentions_the_branch
it "finds notes changed since the track started and skips older ones" finds_notes_changed_since_the_track_started_and_skips_older_ones
it "joins every reason a note matched" joins_every_reason_a_note_matched
it "searches subfolder and sibling worktree memory" searches_subfolder_and_sibling_worktree_memory
it "prints absolute paths" prints_absolute_paths
it "never lists the index" never_lists_the_index
it "prints nothing when the repo has no memory" prints_nothing_when_the_repo_has_no_memory
it "refuses a call with nothing to match on" refuses_a_call_with_nothing_to_match_on
it "refuses a call without a checkout" refuses_a_call_without_a_checkout

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
