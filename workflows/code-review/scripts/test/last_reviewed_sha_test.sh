#!/usr/bin/env bash
# Behavior tests for last-reviewed-sha.sh on stacked branches whose parent is rewritten.
# Run: bash workflows/code-review/scripts/test/last_reviewed_sha_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAST="$HERE/../last-reviewed-sha.sh"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/last-reviewed-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  RUNS="$GREYBEARD_DATA/output/code-review/app/runs"
  mkdir -p "$RUNS" "$WORK/repo"
  cd "$WORK/repo" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  lines 40 > app.rb
  git add -A && git commit -q -m "initial"
  git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b parent
  sed -i.bak 's/^line 5$/parent edit 5/' app.rb && rm app.rb.bak && git commit -qam "parent one"
  sed -i.bak 's/^line 30$/parent edit 30/' app.rb && rm app.rb.bak && git commit -qam "parent two"
  git update-ref refs/remotes/origin/parent HEAD
  git checkout -q -b child
  sed -i.bak 's/^line 20$/child edit 20/' app.rb && rm app.rb.bak && git commit -qam "child"
  printf '# Review Run\n\n**Base:** origin/parent @ %s\n**HEAD SHA:** %s\n' \
    "$(git rev-parse origin/parent)" "$(git rev-parse HEAD)" > "$RUNS/2026-12-21-child.md"
  export REVIEW_BASE=origin/parent
}

lines() { local i; for i in $(seq 1 "$1"); do echo "line $i"; done; }

# Squash the parent's two commits into one with the same content, optionally editing it, then replay the child.
rewrite_parent_and_replay_child() {
  local parent_edit="${1:-}" child_line="${2:-child edit 20}"
  git checkout -q parent
  git reset -q --soft origin/main
  [ -n "$parent_edit" ] && { sed -i.bak "$parent_edit" app.rb && rm app.rb.bak; git add app.rb; }
  git commit -qm "parent squashed"
  git update-ref refs/remotes/origin/parent HEAD
  git checkout -q -b child2
  sed -i.bak "s/^line 20$/$child_line/" app.rb && rm app.rb.bak && git commit -qam "child replayed"
}

check() { "$LAST" app child > "$WORK/out" 2>&1; echo $?; }

fail() { echo "    $1"; sed 's/^/      | /' "$WORK/out"; exit 1; }
assert_eq() { [ "$1" = "$2" ] || fail "expected [$2], got [$1]"; }

it() {
  if ( setup && "$2" ); then passed=$((passed + 1)); echo "ok   $1"
  else failed=$((failed + 1)); echo "FAIL $1"; fi
}

passes_when_the_child_is_replayed_unchanged_onto_a_squashed_parent() {
  rewrite_parent_and_replay_child
  assert_eq "$(check)" 0
}

fails_when_the_replayed_child_changes_an_added_line() {
  rewrite_parent_and_replay_child "" "child edit 20 changed"
  assert_eq "$(check)" 1
}

passes_when_only_the_childs_context_lines_changed_in_the_parent() {
  rewrite_parent_and_replay_child 's/^line 19$/parent fixup 19/'
  assert_eq "$(check)" 0
}

fails_when_head_has_an_extra_commit() {
  rewrite_parent_and_replay_child
  echo "new" >> app.rb && git commit -qam "more"
  assert_eq "$(check)" 1
}

passes_without_review_base_when_the_record_names_the_parent() {
  unset REVIEW_BASE
  rewrite_parent_and_replay_child 's/^line 19$/parent fixup 19/'
  assert_eq "$(check)" 0
}

reads_a_final_sha_line_without_bold_markers() {
  rm "$RUNS"/*.md
  printf '# Review Run\n\n- Final SHA: `%s`\n' "$(git rev-parse HEAD)" > "$RUNS/2026-12-21-child.md"
  assert_eq "$(check)" 0
}

the_later_record_wins_when_two_have_the_same_time() {
  unset REVIEW_BASE
  local reviewed; reviewed="$(git rev-parse HEAD)"
  printf '# Review Run\n\n**Base:** origin/parent @ %s\n**HEAD SHA:** %s\n' \
    "$(git rev-parse origin/parent)" "$(git rev-parse HEAD~1)" > "$RUNS/2026-12-20-child.md"
  printf '# Review Run\n\n**Base:** origin/parent @ %s\n**HEAD SHA:** %s\n' \
    "$(git rev-parse origin/parent)" "$reviewed" > "$RUNS/2026-12-21-child.md"
  touch -t 202612211200 "$RUNS"/*.md
  git commit -q --amend -m "child, message reworded"
  assert_eq "$(check)" 0
}

it "passes when the child is replayed unchanged onto a squashed parent" passes_when_the_child_is_replayed_unchanged_onto_a_squashed_parent
it "fails when the replayed child changes an added line" fails_when_the_replayed_child_changes_an_added_line
it "passes when only the child's context lines changed in the parent" passes_when_only_the_childs_context_lines_changed_in_the_parent
it "fails when HEAD has an extra commit" fails_when_head_has_an_extra_commit
it "passes without REVIEW_BASE when the record names the parent" passes_without_review_base_when_the_record_names_the_parent
it "reads a Final SHA line without bold markers" reads_a_final_sha_line_without_bold_markers
it "the later record wins when two have the same time" the_later_record_wins_when_two_have_the_same_time

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
