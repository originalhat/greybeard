#!/usr/bin/env bash
# Behavior tests for review-precision.py. Run: bash workflows/code-review/scripts/test/review_precision_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../review-precision.py"
passed=0
failed=0

lines() { local i; for i in $(seq 1 "$1"); do echo "${2:-line} $i"; done; }

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/review-precision-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  RUNS="$GREYBEARD_DATA/output/code-review/app/runs"
  SRC="$GREYBEARD_DATA/sources/app"
  mkdir -p "$RUNS" "$SRC" "$WORK/bin"
  git init -q --bare "$WORK/origin.git"

  cd "$SRC" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  git remote add origin "$WORK/origin.git"
  mkdir -p app/models lib/tasks
  lines 40 thing > app/models/thing.rb
  lines 40 other > app/models/other.rb
  lines 40 task > lib/tasks/backfill.rake
  git add -A && git commit -q -m "initial"
  git push -q origin main

  git checkout -q -b feature
  echo "feature" >> app/models/thing.rb
  git add -A && git commit -q -m "feature"
  REVIEWED="$(git rev-parse HEAD)"

  export GH="$WORK/bin/gh"
  PRS="$WORK/prs"
  : > "$PRS"
  cat > "$GH" <<EOF
#!/usr/bin/env bash
# Fake gh: answers 'pr list --head <branch>' and 'pr view <url>' from $PRS (branch|number|state|head).
args="\$*"
while IFS='|' read -r branch number state head; do
  case "\$args" in
    *"/pull/\$number "*)
      printf '{"number":%s,"state":"%s","headRefOid":"%s"}\n' "\$number" "\$state" "\$head"; exit 0 ;;
    *"--head \$branch "*)
      printf '[{"number":%s,"state":"%s","headRefOid":"%s"}]\n' "\$number" "\$state" "\$head"; exit 0 ;;
  esac
done < "$PRS"
echo '[]'
EOF
  chmod +x "$GH"
}

merge_pr() {
  # merge_pr <branch> <number> [state]: publishes the branch's HEAD as the PR's final head.
  git -C "$SRC" push -q origin "HEAD:refs/pull/$2/head"
  echo "$1|$2|${3:-MERGED}|$(git -C "$SRC" rev-parse HEAD)" >> "$PRS"
}

change_line() {
  # change_line <file> <line>
  sed -i.bak "$2s/.*/changed $2/" "$SRC/$1" && rm "$SRC/$1.bak"
  git -C "$SRC" commit -q -am "change $1:$2"
}

record() {
  # record <file> <branch> <sha> <pr-url|none> <findings rows...>
  local file="$1" branch="$2" sha="$3" pr="$4"; shift 4
  {
    printf '# Review Run — app %s\n\n' "$branch"
    printf '**Repo:** app\n**Branch:** %s\n**PR:** %s\n**HEAD SHA:** %s\n\n' "$branch" "$pr" "$sha"
    printf '## Findings\n\n| # | Lens | Finding (one line) | file:line | Outcome | Why |\n|---|------|----|----|----|----|\n'
    printf '%s\n' "$@"
    printf '\n## Tally\n\n✅ 1 passed\n'
  } > "$RUNS/$file"
}

verdicts() { python3 "$SCRIPT" app --tsv > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }
summary() { python3 "$SCRIPT" app "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { ! grep -qF -- "$1" "$WORK/out" || fail "expected output not to contain [$1]"; }
assert_verdict() {
  # assert_verdict <lens> <verdict>
  awk -F'\t' -v l="$1" -v v="$2" '$2==l && $4==v {found=1} END {exit !found}' "$WORK/out" \
    || fail "expected $1 to be $2"
}

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

changed_when_a_branch_commit_after_the_review_touched_the_file() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-A | nil crash | app/models/thing.rb:12 | kept | x |'
  change_line app/models/thing.rb 30
  merge_pr feature 7
  verdicts
  assert_verdict LENS-A changed
}

unchanged_when_no_later_branch_commit_touched_the_file() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-B | slow query | app/models/other.rb:5 | kept | x |'
  change_line app/models/thing.rb 30
  merge_pr feature 7
  verdicts
  assert_verdict LENS-B unchanged
}

ignores_changes_main_brought_in_after_the_review() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-B | slow query | app/models/other.rb:5 | kept | x |'
  git -C "$SRC" checkout -q main
  change_line app/models/other.rb 5
  git -C "$SRC" push -q origin main
  git -C "$SRC" checkout -q feature
  git -C "$SRC" merge -q --no-edit main
  merge_pr feature 7
  verdicts
  assert_verdict LENS-B unchanged
}

ignores_reviewed_commits_that_were_only_rebased() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-A | nil crash | app/models/thing.rb:12 | kept | x |'
  git -C "$SRC" checkout -q main
  change_line app/models/other.rb 5
  git -C "$SRC" push -q origin main
  git -C "$SRC" checkout -q feature
  git -C "$SRC" rebase -q main
  merge_pr feature 7
  verdicts
  assert_verdict LENS-A unchanged
}

resolves_a_bare_basename() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-D | two places | backfill.rake:3,30 | kept | x |'
  change_line lib/tasks/backfill.rake 31
  merge_pr feature 7
  verdicts
  assert_verdict LENS-D changed
}

unknown_when_the_location_names_no_file_in_the_repo() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-E | vague | db/migrate | kept | x |'
  merge_pr feature 7
  verdicts
  assert_verdict LENS-E unknown
}

only_kept_and_promoted_findings_count() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-KEPT | a | app/models/other.rb:5 | kept (ask-user) | x |' \
    '| 2 | LENS-PROMOTED | b | app/models/other.rb:6 | promoted | x |' \
    '| – | LENS-DROPPED | c | app/models/other.rb:7 | dropped (8) | x |' \
    '| 3 | LENS-NIT | d | app/models/other.rb:8 | demoted to nit | x |' \
    '| 4 | LENS-KEPTNIT | e | app/models/other.rb:9 | kept (nit) | x |' \
    '| – | LENS-OLD | f | app/models/other.rb:10 | pre-existing | x |'
  merge_pr feature 7
  verdicts
  assert_verdict LENS-KEPT unchanged
  assert_verdict LENS-PROMOTED unchanged
  assert_out_lacks LENS-DROPPED
  assert_out_lacks LENS-NIT
  assert_out_lacks LENS-KEPTNIT
  assert_out_lacks LENS-OLD
}

skips_prs_that_did_not_merge() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-A | nil crash | app/models/other.rb:5 | kept | x |'
  merge_pr feature 7 CLOSED
  summary
  assert_out_contains "0 kept findings"
  assert_out_contains "1 run on PRs that did not merge"
}

uses_the_pr_url_from_the_record_when_present() {
  record 2026-11-01-feature.md renamed-branch "$REVIEWED" https://github.com/acme/app/pull/7 \
    '| 1 | LENS-A | nil crash | app/models/other.rb:5 | kept | x |'
  merge_pr feature 7
  verdicts
  assert_verdict LENS-A unchanged
  assert_out_contains "#7"
}

counts_a_finding_raised_again_in_a_later_round_once() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-A | nil crash | app/models/other.rb:5 | kept | x |'
  change_line app/models/thing.rb 30
  record 2026-11-02-feature-r2.md feature "$(git -C "$SRC" rev-parse HEAD)" none \
    '| 1 | LENS-A | nil crash again | app/models/other.rb:6 | kept | x |'
  merge_pr feature 7
  verdicts
  [ "$(grep -c 'LENS-A' "$WORK/out")" = 1 ] || fail "expected one LENS-A row"
}

summary_rolls_up_by_lens_and_samples_unchanged_findings() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-A | nil crash | app/models/thing.rb:12 | kept | x |' \
    '| 2 | LENS-B | slow query | app/models/other.rb:5 | kept | x |'
  change_line app/models/thing.rb 12
  merge_pr feature 7
  summary
  assert_out_contains "2 kept findings on 1 merged PR"
  assert_out_contains "| LENS-A | 1 | 1 | 0 | 0 | 0% |"
  assert_out_contains "| LENS-B | 1 | 0 | 1 | 0 | 100% |"
  assert_out_contains "slow query"
}

flags_unchanged_findings_reviewed_at_the_final_commit() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-B | slow query | app/models/other.rb:5 | kept | x |'
  merge_pr feature 7
  summary
  assert_out_contains "1 of them reviewed at the PR's final commit"
  verdicts
  assert_out_contains "final-commit"
}

counts_findings_the_user_dropped_in_interactive_mode() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-A | nil crash | app/models/other.rb:5 | kept | x |'
  printf '\n## Interactive\n\n- #1 dropped by user — not reachable\n' >> "$RUNS/2026-11-01-feature.md"
  merge_pr feature 7
  summary
  assert_out_contains "1 dropped by the user in interactive review"
}

since_skips_older_runs() {
  record 2026-10-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-OLD | a | app/models/other.rb:5 | kept | x |'
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | LENS-NEW | b | app/models/other.rb:6 | kept | x |'
  merge_pr feature 7
  python3 "$SCRIPT" app --tsv --since 2026-10-15 > "$WORK/out" 2>&1
  assert_out_lacks LENS-OLD
  assert_verdict LENS-NEW unchanged
}

credits_each_lens_a_finding_names_under_its_full_name() {
  record 2026-11-01-feature.md feature "$REVIEWED" none \
    '| 1 | TRIGGER / SOC (side note), GOTCHYAS, JOB-CONFIG | shared | app/models/other.rb:5 | kept | x |'
  merge_pr feature 7
  summary
  assert_out_contains "| TRIGGER-COVERAGE | 1 |"
  assert_out_contains "| SEPARATION-OF-CONCERNS | 1 |"
  assert_out_contains "| context | 1 |"
  assert_out_contains "| JOB-CONFIGURATION | 1 |"
  assert_out_lacks "| TRIGGER / SOC"
}

reads_reviewed_commits_that_only_exist_in_another_checkout() {
  git clone -q "$SRC" "$WORK/checkout"
  git -C "$WORK/checkout" checkout -q feature
  echo "amended later" >> "$WORK/checkout/app/models/other.rb"
  git -C "$WORK/checkout" -c user.email=t@e.com -c user.name=T commit -q -am "local only"
  record 2026-11-01-feature.md feature "$(git -C "$WORK/checkout" rev-parse HEAD)" none \
    '| 1 | LENS-A | nil crash | app/models/thing.rb:5 | kept | x |'
  merge_pr feature 7
  python3 "$SCRIPT" app --tsv > "$WORK/out" 2>&1
  assert_verdict LENS-A unknown
  python3 "$SCRIPT" app --tsv --objects-from "$WORK/checkout" > "$WORK/out" 2>&1
  assert_verdict LENS-A unchanged
}

never_borrows_objects_into_the_source_clone() {
  git clone -q "$SRC" "$WORK/elsewhere"
  git -C "$WORK/elsewhere" checkout -q feature
  echo "reviewed" >> "$WORK/elsewhere/app/models/thing.rb"
  git -C "$WORK/elsewhere" -c user.email=t@e.com -c user.name=T commit -q -am "reviewed"
  local reviewed; reviewed="$(git -C "$WORK/elsewhere" rev-parse HEAD)"
  git -C "$WORK/elsewhere" push -q "$WORK/origin.git" "HEAD:refs/review/kept"
  echo "after review" >> "$WORK/elsewhere/app/models/other.rb"
  git -C "$WORK/elsewhere" -c user.email=t@e.com -c user.name=T commit -q -a --amend -m "amended"
  git -C "$WORK/elsewhere" push -q "$WORK/origin.git" "HEAD:refs/pull/7/head"
  local head; head="$(git -C "$WORK/elsewhere" rev-parse HEAD)"
  echo "feature|7|MERGED|$head" >> "$PRS"
  git clone -q "$SRC" "$WORK/checkout"
  git -C "$WORK/checkout" fetch -q "$WORK/origin.git" "refs/pull/7/head"
  record 2026-11-01-feature.md feature "$reviewed" none \
    '| 1 | LENS-B | slow query | app/models/other.rb:5 | kept | x |'
  python3 "$SCRIPT" app --tsv --objects-from "$WORK/checkout" > "$WORK/out" 2>&1
  assert_verdict LENS-B changed
  git -C "$SRC" cat-file -e "$head^{commit}" 2>> "$WORK/out" || fail "the source clone borrowed the PR head"
}

it "changed when a branch commit after the review touched the file" changed_when_a_branch_commit_after_the_review_touched_the_file
it "unchanged when no later branch commit touched the file" unchanged_when_no_later_branch_commit_touched_the_file
it "ignores changes main brought in after the review" ignores_changes_main_brought_in_after_the_review
it "ignores reviewed commits that were only rebased" ignores_reviewed_commits_that_were_only_rebased
it "resolves a bare basename" resolves_a_bare_basename
it "unknown when the location names no file in the repo" unknown_when_the_location_names_no_file_in_the_repo
it "only kept and promoted findings count" only_kept_and_promoted_findings_count
it "skips PRs that did not merge" skips_prs_that_did_not_merge
it "uses the PR URL from the record when present" uses_the_pr_url_from_the_record_when_present
it "counts a finding raised again in a later round once" counts_a_finding_raised_again_in_a_later_round_once
it "summary rolls up by lens and samples unchanged findings" summary_rolls_up_by_lens_and_samples_unchanged_findings
it "flags unchanged findings reviewed at the final commit" flags_unchanged_findings_reviewed_at_the_final_commit
it "counts findings the user dropped in interactive mode" counts_findings_the_user_dropped_in_interactive_mode
it "--since skips older runs" since_skips_older_runs
it "credits each lens a finding names under its full name" credits_each_lens_a_finding_names_under_its_full_name
it "reads reviewed commits that only exist in another checkout" reads_reviewed_commits_that_only_exist_in_another_checkout
it "never borrows objects into the source clone" never_borrows_objects_into_the_source_clone

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
