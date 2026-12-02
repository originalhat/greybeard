#!/usr/bin/env bash
# Behavior tests for overlays.sh. Run: bash workflows/code-review/scripts/test/overlays_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OVERLAYS="$HERE/../overlays.sh"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/overlays-test.XXXXXX")" || exit 1
  WORK="$(cd "$WORK" && pwd -P)"
  export GREYBEARD_DATA="$WORK/data"
  mkdir -p "$GREYBEARD_DATA"
}

touch_file() { mkdir -p "$(dirname "$1")"; echo "# $(basename "$1")" > "$1"; }
manifest() {
  mkdir -p "$GREYBEARD_DATA/overlays/$1"
  cat > "$GREYBEARD_DATA/overlays/$1/OVERLAY.md"
}
run() { "$OVERLAYS" > "$WORK/out" 2> "$WORK/err"; echo $? > "$WORK/status"; }

fail() {
  echo "    $1"
  sed 's/^/      out | /' "$WORK/out"
  sed 's/^/      err | /' "$WORK/err"
  exit 1
}
assert_status() { [ "$(cat "$WORK/status")" = "$1" ] || fail "expected exit $1, got $(cat "$WORK/status")"; }
assert_out() { diff <(printf '%b' "$1") "$WORK/out" > /dev/null || fail "unexpected output"; }
assert_err_contains() { grep -qF -- "$1" "$WORK/err" || fail "expected stderr to contain [$1]"; }
assert_err_empty() { [ ! -s "$WORK/err" ] || fail "expected no stderr"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

prints_nothing_when_no_overlay_is_installed() {
  run
  assert_status 0
  assert_out ""
  assert_err_empty
}

lists_rules_lenses_and_context_from_a_self_contained_overlay() {
  local o="$GREYBEARD_DATA/overlays/team"
  manifest team <<'EOF'
# Team overlay
EOF
  touch_file "$o/lenses/TEAM-B.md"
  touch_file "$o/lenses/TEAM-A.md"
  touch_file "$o/context/TEAM-RULES.md"
  run
  assert_status 0
  assert_out "source\t$o\nrules\t$o/OVERLAY.md\nlens\t$o/lenses/TEAM-A.md\nlens\t$o/lenses/TEAM-B.md\ncontext\t$o/context/TEAM-RULES.md\n"
  assert_err_empty
}

reads_only_the_matching_files_from_a_source_clone() {
  local src="$GREYBEARD_DATA/sources/team-greybeard"
  manifest team <<'EOF'
---
source: sources/team-greybeard
lenses: workflows/code-review/lenses/TEAM-*.md
context: workflows/code-review/context/TEAM-*.md
---
# Team overlay
EOF
  touch_file "$src/workflows/code-review/lenses/TEAM-RISK-REVIEWER.md"
  touch_file "$src/workflows/code-review/lenses/SECURITY-REVIEWER.md"
  touch_file "$src/workflows/code-review/context/TEAM-REVIEW-RULES.md"
  touch_file "$src/workflows/code-review/context/NITS.md"
  run
  assert_status 0
  assert_out "source\t$src\nrules\t$GREYBEARD_DATA/overlays/team/OVERLAY.md\nlens\t$src/workflows/code-review/lenses/TEAM-RISK-REVIEWER.md\ncontext\t$src/workflows/code-review/context/TEAM-REVIEW-RULES.md\n"
}

skips_an_overlay_whose_source_is_missing_and_says_so() {
  manifest team <<'EOF'
---
source: sources/not-cloned
---
EOF
  run
  assert_status 0
  assert_out ""
  assert_err_contains "overlay team: source $GREYBEARD_DATA/sources/not-cloned not found; skipped"
}

warns_when_a_pattern_matches_no_file() {
  manifest team <<'EOF'
---
lenses: lenses/TEAM-*.md
---
EOF
  touch_file "$GREYBEARD_DATA/overlays/team/context/TEAM-RULES.md"
  run
  assert_status 0
  assert_err_contains "overlay team: no lens matches lenses/TEAM-*.md"
  grep -q "^context" "$WORK/out" || fail "expected the context file to still be listed"
}

lists_several_overlays_in_name_order() {
  manifest zeta <<'EOF'
EOF
  manifest alpha <<'EOF'
EOF
  touch_file "$GREYBEARD_DATA/overlays/zeta/lenses/Z.md"
  touch_file "$GREYBEARD_DATA/overlays/alpha/lenses/A.md"
  run
  assert_status 0
  [ "$(grep '^rules' "$WORK/out" | cut -f2)" = "$GREYBEARD_DATA/overlays/alpha/OVERLAY.md
$GREYBEARD_DATA/overlays/zeta/OVERLAY.md" ] || fail "expected alpha before zeta"
}

ignores_a_directory_without_a_manifest() {
  touch_file "$GREYBEARD_DATA/overlays/scratch/lenses/X.md"
  run
  assert_status 0
  assert_out ""
}

it "prints nothing when no overlay is installed" prints_nothing_when_no_overlay_is_installed
it "lists rules, lenses and context from a self-contained overlay" lists_rules_lenses_and_context_from_a_self_contained_overlay
it "reads only the matching files from a source clone" reads_only_the_matching_files_from_a_source_clone
it "skips an overlay whose source is missing, and says so" skips_an_overlay_whose_source_is_missing_and_says_so
it "warns when a pattern matches no file" warns_when_a_pattern_matches_no_file
it "lists several overlays in name order" lists_several_overlays_in_name_order
it "ignores a directory without a manifest" ignores_a_directory_without_a_manifest

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
