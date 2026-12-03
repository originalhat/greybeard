#!/usr/bin/env bash
# Behavior tests for build-train.sh. Run: bash workflows/improve/scripts/test/build_train_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TRAIN="$HERE/../build-train.sh"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/build-train-test.XXXXXX")" || exit 1
  mkdir -p "$WORK/repo"
  cd "$WORK/repo" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  echo base > shared.rb
  git add -A && git commit -q -m "initial"
  git update-ref refs/remotes/origin/main HEAD
}

round() {
  local branch="$1" file="$2" content="${3:-change}"
  git switch -q --no-track -c "$branch" origin/main
  mkdir -p "$(dirname "$file")"
  echo "$content" > "$file"
  git add -A && git commit -q -m "$branch"
  git switch -q main
}

train() { "$TRAIN" "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_eq() { [ "$1" = "$2" ] || fail "expected [$2], got [$1]"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

merges_every_round_onto_main() {
  round improve/r1 app/a.rb
  round improve/r2 app/b.rb
  train improve/train improve/r1 improve/r2
  assert_out_contains "merged: improve/r1"
  assert_out_contains "merged: improve/r2"
  assert_out_contains "train: $(git rev-parse --short improve/train)"
  assert_out_contains "exit 0"
  assert_eq "$(git branch --show-current)" "improve/train"
  git merge-base --is-ancestor improve/r1 HEAD || fail "r1 not in train"
  git merge-base --is-ancestor improve/r2 HEAD || fail "r2 not in train"
}

drops_a_round_that_conflicts_and_keeps_going() {
  round improve/r1 shared.rb one
  round improve/r2 shared.rb two
  round improve/r3 app/c.rb
  train improve/train improve/r1 improve/r2 improve/r3
  assert_out_contains "merged: improve/r1"
  assert_out_contains "dropped: improve/r2 (conflicts: shared.rb)"
  assert_out_contains "merged: improve/r3"
  assert_out_contains "exit 0"
  assert_eq "$(git status --porcelain)" ""
  git merge-base --is-ancestor improve/r2 HEAD && fail "r2 should not be in train"
  true
}

fails_when_nothing_merges() {
  round improve/r1 shared.rb one
  echo other > shared.rb && git add -A && git commit -q -m "main moved"
  git update-ref refs/remotes/origin/main HEAD
  train improve/train improve/r1
  assert_out_contains "dropped: improve/r1"
  assert_out_contains "exit 1"
}

refuses_a_dirty_checkout() {
  round improve/r1 app/a.rb
  echo dirty >> shared.rb
  train improve/train improve/r1
  assert_out_contains "checkout has uncommitted changes"
  assert_out_contains "exit 2"
}

refuses_to_reuse_an_existing_train_branch() {
  round improve/r1 app/a.rb
  git branch improve/train
  train improve/train improve/r1
  assert_out_contains "improve/train already exists"
  assert_out_contains "exit 2"
}

retries_a_merge_that_fails_without_a_conflict() {
  round improve/r1 app/a.rb
  round improve/r2 app/b.rb
  local real_git; real_git="$(command -v git)"
  mkdir -p "$WORK/bin"
  cat > "$WORK/bin/git" <<EOF
#!/usr/bin/env bash
if [ "\$1" = merge ] && [ "\${*: -1}" = improve/r2 ] && [ ! -f "$WORK/failed-once" ]; then
  touch "$WORK/failed-once"
  echo "fatal: Unable to create index.lock: File exists" >&2
  exit 128
fi
exec "$real_git" "\$@"
EOF
  chmod +x "$WORK/bin/git"
  PATH="$WORK/bin:$PATH" train improve/train improve/r1 improve/r2
  assert_out_contains "merged: improve/r1"
  assert_out_contains "merged: improve/r2"
  assert_out_contains "exit 0"
}

reports_a_merge_that_keeps_failing_without_a_conflict() {
  round improve/r1 app/a.rb
  round improve/r2 app/b.rb
  local real_git; real_git="$(command -v git)"
  mkdir -p "$WORK/bin"
  cat > "$WORK/bin/git" <<EOF
#!/usr/bin/env bash
if [ "\$1" = merge ] && [ "\${*: -1}" = improve/r2 ]; then
  echo "fatal: Unable to create index.lock: File exists" >&2
  exit 128
fi
exec "$real_git" "\$@"
EOF
  chmod +x "$WORK/bin/git"
  PATH="$WORK/bin:$PATH" train improve/train improve/r1 improve/r2
  assert_out_contains "merged: improve/r1"
  assert_out_contains "dropped: improve/r2 (merge failed: fatal: Unable to create index.lock: File exists)"
  assert_out_contains "exit 0"
  assert_eq "$(git status --porcelain)" ""
}

it "merges every round onto main" merges_every_round_onto_main
it "drops a round that conflicts and keeps going" drops_a_round_that_conflicts_and_keeps_going
it "fails when nothing merges" fails_when_nothing_merges
it "refuses a dirty checkout" refuses_a_dirty_checkout
it "refuses to reuse an existing train branch" refuses_to_reuse_an_existing_train_branch
it "retries a merge that fails without a conflict" retries_a_merge_that_fails_without_a_conflict
it "reports a merge that keeps failing without a conflict" reports_a_merge_that_keeps_failing_without_a_conflict

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
