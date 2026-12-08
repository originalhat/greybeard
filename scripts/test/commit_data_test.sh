#!/usr/bin/env bash
# Behavior tests for commit-data.sh. Run: bash scripts/test/commit_data_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMMIT="$HERE/../commit-data.sh"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/commit-data-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  git init -q --bare -b main "$WORK/remote.git"
  mkdir -p "$GREYBEARD_DATA/output/validate/app" "$GREYBEARD_DATA/output/improve/app"
  cd "$GREYBEARD_DATA" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  echo seed > output/seed.md
  git add -A && git commit -q -m "initial"
  git remote add origin "$WORK/remote.git"
  git push -q -u origin main 2>/dev/null
}

teardown() { cd / && rm -rf "$WORK"; }
remote_head() { git --git-dir="$WORK/remote.git" rev-parse main; }

check() {
  local name="$1"; shift
  if "$@"; then passed=$((passed + 1)); echo "ok   $name"
  else failed=$((failed + 1)); echo "FAIL $name"; fi
}

commits_only_the_given_paths() {
  setup
  echo report > output/validate/app/report.md
  echo other > output/improve/app/state.json
  "$COMMIT" "validate: app run" output/validate/app >/dev/null
  local committed; committed="$(git show --name-only --format= HEAD)"
  local still_dirty; still_dirty="$(git status --short)"
  teardown
  [ "$committed" = "output/validate/app/report.md" ] && [ "$still_dirty" = "?? output/improve/" ]
}

pushes_the_commit_to_origin() {
  setup
  echo report > output/validate/app/report.md
  "$COMMIT" "validate: app run" output/validate/app >/dev/null
  local ok=1; [ "$(git rev-parse HEAD)" = "$(remote_head)" ] && ok=0
  teardown; return $ok
}

uses_the_message_given() {
  setup
  echo report > output/validate/app/report.md
  "$COMMIT" "validate: app run" output/validate/app >/dev/null
  local subject; subject="$(git log -1 --format=%s)"
  teardown
  [ "$subject" = "validate: app run" ]
}

accepts_absolute_paths_inside_the_data_dir() {
  setup
  echo report > output/validate/app/report.md
  "$COMMIT" "validate: app run" "$GREYBEARD_DATA/output/validate/app/report.md" >/dev/null
  local committed; committed="$(git show --name-only --format= HEAD)"
  teardown
  [ "$committed" = "output/validate/app/report.md" ]
}

does_nothing_when_the_paths_are_unchanged() {
  setup
  local before; before="$(git rev-parse HEAD)"
  local out; out="$("$COMMIT" "validate: app run" output/seed.md)"; local rc=$?
  local after; after="$(git rev-parse HEAD)"
  teardown
  [ $rc -eq 0 ] && [ "$before" = "$after" ] && [[ "$out" == *"nothing to commit"* ]]
}

commits_locally_when_there_is_no_origin() {
  setup
  git remote remove origin
  echo report > output/validate/app/report.md
  local out; out="$("$COMMIT" "validate: app run" output/validate/app)"; local rc=$?
  local dirty; dirty="$(git status --short)"
  teardown
  [ $rc -eq 0 ] && [ -z "$dirty" ] && [[ "$out" == *"no origin"* ]]
}

keeps_the_commit_local_when_the_push_is_rejected() {
  setup
  local other="$WORK/other"
  git clone -q "$WORK/remote.git" "$other"
  (cd "$other" && git -c user.email=t@e.com -c user.name=T commit -q --allow-empty -m "elsewhere" && git push -q origin main 2>/dev/null)
  echo report > output/validate/app/report.md
  local out; out="$("$COMMIT" "validate: app run" output/validate/app)"; local rc=$?
  local subject; subject="$(git log -1 --format=%s)"
  local dirty; dirty="$(git status --short)"
  teardown
  [ $rc -eq 0 ] && [ "$subject" = "validate: app run" ] && [ -z "$dirty" ] && [[ "$out" == *"push failed"* ]]
}

skips_when_the_data_dir_is_not_a_git_repo() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/commit-data-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  mkdir -p "$GREYBEARD_DATA/output"
  echo report > "$GREYBEARD_DATA/output/report.md"
  local out; out="$("$COMMIT" "validate: app run" output/report.md)"; local rc=$?
  local present=1; [ -f "$GREYBEARD_DATA/output/report.md" ] && present=0
  teardown
  [ $rc -eq 0 ] && [ $present -eq 0 ] && [[ "$out" == *"not a git repo"* ]]
}

refuses_without_a_path() {
  setup
  "$COMMIT" "validate: app run" >/dev/null 2>&1; local rc=$?
  teardown
  [ $rc -ne 0 ]
}

check "commits only the given paths" commits_only_the_given_paths
check "pushes the commit to origin" pushes_the_commit_to_origin
check "uses the message given" uses_the_message_given
check "accepts absolute paths inside the data dir" accepts_absolute_paths_inside_the_data_dir
check "does nothing when the paths are unchanged" does_nothing_when_the_paths_are_unchanged
check "commits locally when there is no origin" commits_locally_when_there_is_no_origin
check "keeps the commit local when the push is rejected" keeps_the_commit_local_when_the_push_is_rejected
check "skips when the data dir is not a git repo" skips_when_the_data_dir_is_not_a_git_repo
check "refuses without a path" refuses_without_a_path

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
