#!/usr/bin/env bash
# Behavior tests for phi-lint.py. Run: bash scripts/test/phi_lint_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINT="$HERE/../phi-lint.py"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/phi-lint-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  mkdir -p "$GREYBEARD_DATA/overlays"
  cd "$WORK" || exit 1
}

teardown() { cd / && rm -rf "$WORK"; }

patterns() { printf "$1" > "$GREYBEARD_DATA/overlays/phi-patterns.txt"; }

lint() {
  out="$(printf '%s\n' "$1" | python3 "$LINT" 2>&1)"
  rc=$?
}

assert() {
  local name="$1"; shift
  if "$@"; then passed=$((passed + 1))
  else failed=$((failed + 1)); echo "FAIL $name (rc=${rc:-} out=${out:-})"; fi
}

it() { setup; "$@"; teardown; }

fires() {
  lint "$2"
  assert "fires $1: $2" test "$rc:$out" = "1:-:1: $1"
}

quiet() {
  lint "$1"
  assert "quiet: $1" test "$rc:$out" = "0:"
}

generic_rules_fire() {
  fires email 'write to jane.roe+hsa@gmail.com today'
  fires phone 'call (512) 555-0142'
  fires phone 'call 512-555-0142.'
  fires phone 'call 512.555.0142'
  fires phone 'call +1 512 555 0142'
  fires ssn 'on file as 123-45-6789'
  fires birth-date 'DOB: 1984-03-09'
  fires birth-date 'born 3/9/84'
  fires birth-date 'date of birth is March 9, 1984'
  fires birth-date '9 Mar 1984 is the birth date'
  fires birth-date 'date_of_birth: "1984-03-09"'
  fires uuid 'record 3f2b9c1e-8a4d-4e2f-9b1a-0c5d6e7f8a9b'
  fires long-number 'id 123456789 is affected'
  fires long-number 'ids [4400123987,'
  fires record-url 'https://app.example.com/members/48213'
  fires record-url 'see https://app.example.com/internal/claim/BC24610000001/edit'
  fires record-url 'GET /patients/991'
  fires birth-date '**DOB:** 1984-03-09'
  fires long-number 'member `4400123987` is affected'
  lint 'https://app.example.com/individuals/3f2b9c1e-8a4d-4e2f-9b1a-0c5d6e7f8a9b?tab=1'
  assert "record url with uuid" test "$rc:$out" = "1:-:1: uuid
-:1: record-url"
}

ordinary_record_text_is_quiet() {
  quiet '**Location:** `app/models/payment.rb:120-145` (`Payment#total`)'
  quiet '[`claim.rb:L5-L7`](../../sources/app/domains/claims/models/claim.rb#L5-L7)'
  quiet 'fixed in 9afec27 and 877df09a1c4e2b3f5d6a7c8e9f0a1b2c3d4e5f6a'
  quiet 'ticket ABC-1234, PR #12345, PR 9807'
  quiet 'costs $1,250,000.00 or $1000000000 cents, 100000000.50 total'
  quiet 'verified 2026-12-31; effective 1/1/2027'
  quiet 'the member is born into the plan; see `date_of_birth` and `dob`'
  quiet 'the `dob` column was added long before this rule was last re-verified on 2026-12-31'
  quiet 'migration `20261104153000` adds the column'
  quiet 'route `/members/:id` and `/internal/member/{uuid}` and `/claims/<id>`'
  quiet 'domains/claims/2026-01-01-notes.md and app/views/members/_row.haml'
  quiet 'https://example.com/issue/12345/some-slug'
  quiet 'git@github.com:acme/myapp.git'
  quiet 'user@example.com and admin@example.org are fixtures'
  quiet 'logo@2x.png'
  quiet 'slack.com/archives/C0AB12CDE/p1712345678901234'
  quiet '- Commit `3564231442` "Group identification (#88)"'
  quiet 'introduced commit `3564231442` (#88)'
  quiet '- `a528a7b789` (#9140), `3480111362` (#9634); specs'
  quiet 'PR `4434514190` "Faster uploads"'
  quiet 'added alongside `4821907356`/`d12345f678`'
  quiet 'see `db/migrate/202610292*`'
  quiet 'placeholder NPI 9999999999 and 000000000'
  quiet 'the form accepts (555) 123-4567, 555-123-4567, 5551234567 and +15551234567'
  quiet '**Amended 2026-12-31 (#9):** the birthday also ends the role'
  quiet 'guard (added 2026-12-31):** `dob, answers` are filtered'
  quiet '- [ ] retries 3 times, 250 lines, 8 files'
}

reports_path_line_and_rule_but_never_the_text() {
  printf 'clean\nSECRETNAME jane.roe@gmail.com 123-45-6789\n' > record.md
  out="$(python3 "$LINT" record.md 2>&1)"; rc=$?
  assert "exits 1" test "$rc" -eq 1
  assert "one hit per rule" test "$out" = "record.md:2: email
record.md:2: ssn"
  assert "no matched text" test "${out/jane/}" = "$out"
  assert "no line text" test "${out/SECRETNAME/}" = "$out"
}

reads_several_files_and_stdin() {
  echo 'fine' > clean.md
  echo 'call 512-555-0142' > dirty.md
  out="$(echo '123-45-6789' | python3 "$LINT" clean.md dirty.md - 2>&1)"; rc=$?
  assert "reports each source" test "$rc:$out" = "1:dirty.md:1: phone
-:1: ssn"
  out="$(python3 "$LINT" clean.md 2>&1)"; rc=$?
  assert "clean file exits 0 silently" test "$rc:$out" = "0:"
}

private_patterns_add_rules() {
  patterns '# comment\n\nmember-number\t\\bMBR\\d{5}\\b\n'
  fires member-number 'see MBR00042'
}

private_allow_lines_remove_safe_spans_only() {
  patterns 'allow\tsupport@acme\\.test\n'
  quiet 'write support@acme.test'
  fires email 'support@acme.test or jane@acme.test'
}

patterns_flag_overrides_the_default() {
  patterns 'from-default\tapple\n'
  printf 'from-flag\tbanana\n' > other.txt
  out="$(echo 'apple banana' | python3 "$LINT" --patterns other.txt 2>&1)"; rc=$?
  assert "uses only the given file" test "$rc:$out" = "1:-:1: from-flag"
}

usage_errors_exit_2() {
  echo ok > clean.md
  python3 "$LINT" --nope clean.md >/dev/null 2>&1; rc=$?
  assert "unknown flag" test "$rc" -eq 2
  python3 "$LINT" missing.md >/dev/null 2>&1; rc=$?
  assert "missing input" test "$rc" -eq 2
  python3 "$LINT" --patterns nope.txt clean.md >/dev/null 2>&1; rc=$?
  assert "missing patterns file" test "$rc" -eq 2
  patterns 'broken\t(\n'
  python3 "$LINT" clean.md >/dev/null 2>&1; rc=$?
  assert "invalid regex" test "$rc" -eq 2
  patterns 'no-tab-here\n'
  python3 "$LINT" clean.md >/dev/null 2>&1; rc=$?
  assert "line without a tab" test "$rc" -eq 2
}

it generic_rules_fire
it ordinary_record_text_is_quiet
it reports_path_line_and_rule_but_never_the_text
it reads_several_files_and_stdin
it private_patterns_add_rules
it private_allow_lines_remove_safe_spans_only
it patterns_flag_overrides_the_default
it usage_errors_exit_2

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
