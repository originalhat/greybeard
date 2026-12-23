#!/usr/bin/env bash
# Behavior tests for check-public.py. Run: bash scripts/test/check_public_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$HERE/../check-public.py"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/check-public-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  mkdir -p "$GREYBEARD_DATA/overlays"
  printf '# company and repos\n(?i)\\bacmecorp\\b\n\n\\bSECRET-\\d+\n' > "$GREYBEARD_DATA/overlays/public-denylist.txt"
  mkdir "$WORK/repo" && cd "$WORK/repo" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  echo "generic text" > clean.md
  git add -A && git commit -q -m "initial"
}

teardown() { cd / && rm -rf "$WORK"; }

check() {
  local name="$1"; shift
  if "$@"; then passed=$((passed + 1)); echo "ok   $name"
  else failed=$((failed + 1)); echo "FAIL $name"; fi
}

passes_a_clean_staged_change() {
  setup
  echo "more generic text" >> clean.md && git add clean.md
  python3 "$CHECK" >/dev/null 2>&1; local rc=$?
  teardown; [ $rc -eq 0 ]
}

blocks_a_staged_line_that_matches_case_insensitively() {
  setup
  printf 'line one\nWorks at AcmeCorp now\n' > notes.md && git add notes.md
  local out; out="$(python3 "$CHECK" 2>&1)"; local rc=$?
  teardown
  [ $rc -eq 1 ] && [[ "$out" == *"notes.md:2"* ]] && [[ "$out" == *"AcmeCorp"* ]]
}

ignores_matches_already_committed() {
  setup
  echo "acmecorp" > old.md && git add old.md && git commit -q -m old
  echo "generic" >> clean.md && git add clean.md
  python3 "$CHECK" >/dev/null 2>&1; local rc=$?
  teardown; [ $rc -eq 0 ]
}

ignores_removed_lines() {
  setup
  echo "acmecorp" > old.md && git add old.md && git commit -q -m old
  git rm -q old.md
  python3 "$CHECK" >/dev/null 2>&1; local rc=$?
  teardown; [ $rc -eq 0 ]
}

checks_a_commit_message_file() {
  setup
  echo "Fix SECRET-42 rollout" > "$WORK/msg"
  local out; out="$(python3 "$CHECK" --msg "$WORK/msg" 2>&1)"; local rc=$?
  teardown
  [ $rc -eq 1 ] && [[ "$out" == *"SECRET-42"* ]]
}

ignores_comment_lines_in_a_commit_message() {
  setup
  printf 'Generic subject\n# On branch acmecorp-thing\n' > "$WORK/msg"
  python3 "$CHECK" --msg "$WORK/msg" >/dev/null 2>&1; local rc=$?
  teardown; [ $rc -eq 0 ]
}

checks_every_tracked_file_with_all() {
  setup
  echo "acmecorp" > old.md && git add old.md && git commit -q -m old
  local out; out="$(python3 "$CHECK" --all 2>&1)"; local rc=$?
  teardown
  [ $rc -eq 1 ] && [[ "$out" == *"old.md:1"* ]]
}

warns_and_passes_without_a_denylist() {
  setup
  rm "$GREYBEARD_DATA/overlays/public-denylist.txt"
  echo "acmecorp" > notes.md && git add notes.md
  local out; out="$(python3 "$CHECK" 2>&1)"; local rc=$?
  teardown
  [ $rc -eq 0 ] && [[ "$out" == *"no denylist"* ]]
}

check "passes a clean staged change" passes_a_clean_staged_change
check "blocks a staged line that matches, case-insensitively" blocks_a_staged_line_that_matches_case_insensitively
check "ignores matches already committed" ignores_matches_already_committed
check "ignores removed lines" ignores_removed_lines
check "checks a commit message file" checks_a_commit_message_file
check "ignores comment lines in a commit message" ignores_comment_lines_in_a_commit_message
check "checks every tracked file with --all" checks_every_tracked_file_with_all
check "warns and passes without a denylist" warns_and_passes_without_a_denylist

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
