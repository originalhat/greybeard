#!/usr/bin/env bash
# Behavior tests for golden.py. Run: bash workflows/code-review/scripts/test/golden_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../golden.py"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/golden-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  GOLDEN="$GREYBEARD_DATA/output/code-review/golden"
  CLONE="$GREYBEARD_DATA/sources/app"
  mkdir -p "$GOLDEN" "$CLONE"
  git init -q --bare "$WORK/origin.git"

  cd "$CLONE" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  git remote add origin "$WORK/origin.git"
  echo base > app.rb && git add -A && git commit -q -m initial
  git push -q origin main
  BASE="$(git rev-parse HEAD)"

  git clone -q "$WORK/origin.git" "$WORK/elsewhere"
  git -C "$WORK/elsewhere" checkout -q -b feature
  echo bug >> "$WORK/elsewhere/app.rb"
  git -C "$WORK/elsewhere" -c user.email=t@e.com -c user.name=T commit -q -am "introduce the bug"
  HEAD_SHA="$(git -C "$WORK/elsewhere" rev-parse HEAD)"
  git -C "$WORK/elsewhere" push -q origin "HEAD:refs/pull/7/head"

  cat > "$GOLDEN/cases.json" <<EOF
{ "cases": [
  { "id": "G-1", "repo": "app", "pr": 7, "base": "$BASE", "head": "$HEAD_SHA", "lens": "IDEMPOTENCY",
    "expected": "retry sends twice", "locations": ["app.rb:2"] },
  { "id": "G-2", "repo": "app", "pr": 8, "base": "$BASE", "head": "$HEAD_SHA", "lens": "AUTH-SECURITY",
    "expected": "anyone can edit anyone", "locations": ["app.rb:1"] }
] }
EOF
  cd "$WORK" || exit 1
}

grade() {
  # grade <label> <id> <verdict> [raised_by] [kept]
  mkdir -p "$GOLDEN/runs/$1"
  printf '{"id": "%s", "verdict": "%s", "raised_by": "%s", "row": "#1", "kept": %s, "note": "n"}\n' \
    "$2" "$3" "${4:-}" "${5:-3}" > "$GOLDEN/runs/$1/$2.grade.json"
}

run() { python3 "$SCRIPT" "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { ! grep -qF -- "$1" "$WORK/out" || fail "expected output not to contain [$1]"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

lists_every_case() {
  run cases
  assert_out_contains "G-1	app	$BASE	$HEAD_SHA	IDEMPOTENCY"
  assert_out_contains "G-2	app"
}

lists_only_the_cases_a_lens_owns() {
  run cases --lens AUTH-SECURITY
  assert_out_contains "G-2"
  assert_out_lacks "G-1"
}

lists_only_named_cases_and_rejects_unknown_ones() {
  run cases --ids G-1
  assert_out_contains "G-1"
  assert_out_lacks "G-2"
  run cases --ids G-9
  assert_out_contains "unknown case: G-9"
  assert_out_contains "exit 2"
}

prepare_pins_a_worktree_at_the_case_head() {
  run prepare G-1
  local path; path="$(head -1 "$WORK/out")"
  [ "$(git -C "$path" rev-parse HEAD)" = "$HEAD_SHA" ] || fail "worktree is not at the case head"
  git -C "$path" merge-base --is-ancestor "$BASE" HEAD || fail "base is not an ancestor"
  [ "$(git -C "$CLONE" rev-parse --abbrev-ref HEAD)" = "main" ] || fail "the shared clone moved"
  run prepare G-1
  assert_out_contains "exit 0"
}

cleanup_removes_the_worktree() {
  run prepare G-1
  local path; path="$(head -1 "$WORK/out")"
  [ -d "$path" ] || fail "prepare made no worktree"
  run cleanup G-1
  [ ! -d "$path" ] || fail "worktree still exists"
}

score_counts_verdicts_and_lists_cases_not_run() {
  grade base G-1 caught IDEMPOTENCY 4
  run score base
  assert_out_contains "Caught 1 of 1"
  assert_out_contains "not run: G-2"
  assert_out_contains "| G-1 | IDEMPOTENCY | caught | IDEMPOTENCY | 4 |"
  [ -f "$GOLDEN/runs/base/RESULTS.md" ] || fail "RESULTS.md not written"
}

score_compares_against_a_baseline() {
  grade base G-1 caught IDEMPOTENCY
  grade base G-2 missed
  grade next G-1 dropped IDEMPOTENCY
  grade next G-2 caught AUTH-SECURITY
  run score next --baseline base
  assert_out_contains "Regressions: G-1 caught → dropped"
  assert_out_contains "Gains: G-2 missed → caught"
}

score_compares_against_the_accepted_baseline_by_default() {
  grade base G-1 caught IDEMPOTENCY
  grade next G-1 missed
  echo base > "$GOLDEN/BASELINE"
  run score next
  assert_out_contains "## Against base"
  assert_out_contains "Regressions: G-1 caught → missed"
  run score base
  assert_out_lacks "## Against"
}

score_rejects_an_unknown_verdict() {
  grade base G-1 maybe
  run score base
  assert_out_contains "G-1: unknown verdict maybe"
  assert_out_contains "exit 2"
}

it "lists every case" lists_every_case
it "lists only the cases a lens owns" lists_only_the_cases_a_lens_owns
it "lists only named cases and rejects unknown ones" lists_only_named_cases_and_rejects_unknown_ones
it "prepare pins a worktree at the case head" prepare_pins_a_worktree_at_the_case_head
it "cleanup removes the worktree" cleanup_removes_the_worktree
it "score counts verdicts and lists cases not run" score_counts_verdicts_and_lists_cases_not_run
it "score compares against a baseline" score_compares_against_a_baseline
it "score compares against the accepted baseline by default" score_compares_against_the_accepted_baseline_by_default
it "score rejects an unknown verdict" score_rejects_an_unknown_verdict

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
