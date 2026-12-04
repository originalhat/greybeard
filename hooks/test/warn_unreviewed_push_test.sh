#!/usr/bin/env bash
# Behavior tests for warn-unreviewed-push.sh. Run: bash hooks/test/warn_unreviewed_push_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/../warn-unreviewed-push.sh"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/warn-push-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  RUNS="$GREYBEARD_DATA/output/code-review/app/runs"
  mkdir -p "$RUNS" "$WORK/app"
  cd "$WORK/app" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  git remote add origin https://github.com/acme/app.git
  mkdir -p app/models
  printf 'a\nb\nc\n' > app/models/other.rb
  git add -A && git commit -q -m "initial"
  git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b feature
  echo "feature" >> app/models/other.rb
  git commit -q -am "feature"
}

record() {
  # record <outcome-row> [extra sections]
  {
    printf '# Review Run — app feature\n\n**Repo:** app\n**Branch:** feature\n**HEAD SHA:** %s\n**Mode:** plain\n\n' "$(git rev-parse HEAD)"
    printf '## Findings\n\n| # | Lens | Finding (one line) | file:line | Outcome | Why |\n|---|---|---|---|---|---|\n%s\n' "$1"
    printf '%b' "${2:-}"
  } > "$RUNS/2026-11-01-feature.md"
}

push() {
  jq -n --arg cwd "$WORK/app" '{tool_input: {command: "git push -u origin feature"}, cwd: $cwd}' \
    | bash "$HOOK" > "$WORK/out" 2>&1
  echo "exit $?" >> "$WORK/out"
}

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

silent_when_head_is_reviewed_and_nothing_is_open() {
  record '| 1 | IDEMPOTENCY | double send | app/models/other.rb:2 | kept | x |' '\n## Decisions\n\n- #1 accepted — upstream dedupes\n'
  push
  assert_out_lacks "systemMessage"
  assert_out_contains "exit 0"
}

warns_about_open_findings_on_a_reviewed_push() {
  record '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:2 | kept | x |'
  push
  assert_out_contains "OPEN REVIEW FINDINGS"
  assert_out_contains "double send on retry"
  assert_out_lacks "UNREVIEWED PUSH"
  assert_out_contains "exit 0"
}

warns_about_both_when_unreviewed_and_open() {
  record '| 1 | IDEMPOTENCY | double send on retry | app/models/other.rb:2 | kept | x |'
  echo "more" > app/models/new.rb && git add -A && git commit -q -m "after review"
  push
  assert_out_contains "UNREVIEWED PUSH"
  assert_out_contains "double send on retry"
}

warns_unreviewed_when_no_record_exists() {
  push
  assert_out_contains "UNREVIEWED PUSH"
  assert_out_contains "No code-review run record"
  assert_out_lacks "OPEN REVIEW FINDINGS"
}

it "silent when HEAD is reviewed and nothing is open" silent_when_head_is_reviewed_and_nothing_is_open
it "warns about open findings on a reviewed push" warns_about_open_findings_on_a_reviewed_push
it "warns about both when unreviewed and open" warns_about_both_when_unreviewed_and_open
it "warns unreviewed when no record exists" warns_unreviewed_when_no_record_exists

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
