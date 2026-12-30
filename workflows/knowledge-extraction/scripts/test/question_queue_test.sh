#!/usr/bin/env bash
# Behavior tests for question-queue.py. Run: bash workflows/knowledge-extraction/scripts/test/question_queue_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../question-queue.py"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/question-queue-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  KB="$GREYBEARD_DATA/output/knowledge-extraction/app"
  mkdir -p "$KB"

  cat > "$KB/open-questions.md" <<'EOF'
# Open Questions: app

**Status:** `draft`

## Claims Domain

### Q-CLMS-001: Low one, first in the file

**Domain:** Claims
**Priority:** `Low`
**Status:** `open`
**Audience:** Product
**Raised:** 2026-03-30

#### The Question

Should paper stop for dependents?

---

### Q-CLMS-002: Already settled

**Domain:** Claims
**Priority:** `Critical`
**Status:** `answered`

---

### Q-CLMS-003: Critical one

**Domain:** Claims
**Priority:** `Critical`
**Status:** `open`
**Audience:** Engineering

---

### Q-CLMS-004: Half settled

**Domain:** Claims
**Priority:** `High`
**Status:** `partially answered`

---

### Q-CLMS-005: Filed as a defect

**Domain:** Claims
**Priority:** `High`
**Status:** `tracked as defect OPS-12`

---

## Catch-Up Questions

#### Q-017: Short-format question
**Status:** Open · **sharpened 2026-09-10** · **Domain:** billing · **Priority:** High · **Date raised:** 2026-07-21
Is the welcome drip meant to skip trial accounts?

#### Q-018: Resolved in bold
**Status:** **Resolved 2026-09-10**
**Priority:** High

#### Q-019: No priority yet
**Status:** Open
**Domain:** billing
EOF
}

queue() { python3 "$SCRIPT" "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }
ids() { grep -oE '^Q-[A-Z0-9-]+' "$WORK/out" | tr '\n' ' '; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { grep -qF -- "$1" "$WORK/out" && fail "expected output not to contain [$1]"; true; }
assert_ids() { [ "$(ids)" = "$1 " ] || fail "expected ids [$1] but got [$(ids)]"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
  rm -rf "${WORK:-/nonexistent}"
}

lists_open_questions_highest_priority_first() {
  queue next app
  assert_ids "Q-CLMS-003 Q-CLMS-004 Q-017 Q-CLMS-001 Q-019"
  assert_out_contains "exit 0"
}

shows_what_the_researcher_needs_to_find_each_one() {
  queue next app
  assert_out_contains "Critical one"
  assert_out_contains "Engineering"
  assert_out_contains "billing"
  assert_out_contains "2026-07-21"
}

leaves_out_settled_tracked_and_resolved_questions() {
  queue next app
  assert_out_lacks "Q-CLMS-002"
  assert_out_lacks "Q-CLMS-005"
  assert_out_lacks "Q-018"
}

stops_at_the_limit() {
  queue next app --limit 2
  assert_ids "Q-CLMS-003 Q-CLMS-004"
}

skips_a_question_tried_recently() {
  queue record app Q-CLMS-003 no-change --today 2026-12-01
  assert_out_contains "exit 0"
  queue next app --today 2026-12-10
  assert_out_lacks "Q-CLMS-003"
}

brings_a_question_back_after_the_cooldown() {
  queue record app Q-CLMS-003 no-change --today 2026-12-01
  queue next app --today 2027-01-05
  assert_out_contains "Q-CLMS-003"
  queue next app --today 2026-12-10 --cooldown-days 5
  assert_out_contains "Q-CLMS-003"
}

keeps_a_parked_question_out_past_the_cooldown() {
  queue record app Q-CLMS-003 needs-person --today 2026-12-01
  queue record app Q-017 needs-data --today 2026-12-01
  queue next app --today 2027-06-01
  assert_out_lacks "Q-CLMS-003"
  assert_out_lacks "Q-017"
}

brings_any_question_back_when_its_text_changes() {
  queue record app Q-CLMS-003 needs-person --today 2026-12-01
  printf '\n**2026-12-05 catch-up (UPDATE):** the gate moved.\n' > "$WORK/note"
  python3 - "$KB/open-questions.md" "$WORK/note" <<'EOF'
import sys
path, note = sys.argv[1], open(sys.argv[2]).read()
text = open(path).read()
marker = "**Audience:** Engineering\n"
open(path, "w").write(text.replace(marker, marker + note))
EOF
  queue next app --today 2026-12-06
  assert_out_contains "Q-CLMS-003"
}

lists_the_questions_parked_for_one_reason() {
  queue record app Q-CLMS-003 needs-person --today 2026-12-01
  queue record app Q-017 needs-data --today 2026-12-01
  queue list app --outcome needs-data
  assert_ids "Q-017"
}

drops_a_parked_question_from_the_list_once_it_is_answered() {
  queue record app Q-CLMS-001 needs-data --today 2026-12-01
  python3 - "$KB/open-questions.md" <<'EOF'
import sys
path = sys.argv[1]
text = open(path).read()
head, rest = text.split("### Q-CLMS-001", 1)
open(path, "w").write(head + "### Q-CLMS-001" + rest.replace("**Status:** `open`", "**Status:** `answered`", 1))
EOF
  queue list app --outcome needs-data
  assert_out_lacks "Q-CLMS-001"
}

counts_the_backlog() {
  queue record app Q-CLMS-003 needs-person --today 2026-12-01
  queue record app Q-017 no-change --today 2026-12-01
  queue status app --today 2026-12-02
  assert_out_contains "open: 5"
  assert_out_contains "Critical 1"
  assert_out_contains "High 2"
  assert_out_contains "unrated 1"
  assert_out_contains "never tried: 3"
  assert_out_contains "needs-person 1"
  assert_out_contains "no-change 1"
  assert_out_contains "settled: 3"
}

refuses_an_unknown_question_or_outcome() {
  queue record app Q-NOPE-001 no-change
  assert_out_contains "Q-NOPE-001"
  assert_out_contains "exit 2"
  queue record app Q-CLMS-003 solved
  assert_out_contains "exit 2"
  [ ! -e "$KB/question-attempts.json" ] || fail "expected no attempts file after refused records"
}

keeps_attempts_apart_from_the_extraction_state() {
  echo '{ "repo": "app", "last_extracted_sha": "abc" }' > "$KB/.extraction-state.json"
  queue record app Q-CLMS-003 no-change --today 2026-12-01
  grep -q '"last_extracted_sha": "abc"' "$KB/.extraction-state.json" || fail "extraction state changed"
  grep -q 'Q-CLMS-003' "$KB/question-attempts.json" || fail "attempt not written to question-attempts.json"
  grep -q 'Q-CLMS-003' "$KB/.extraction-state.json" && fail "attempt written into extraction state"
  true
}

says_so_when_the_repo_has_no_questions() {
  queue next other_repo
  assert_out_contains "No open-questions.md for other_repo"
  assert_out_contains "exit 0"
}

it "lists open questions, highest priority first" lists_open_questions_highest_priority_first
it "shows what the researcher needs to find each one" shows_what_the_researcher_needs_to_find_each_one
it "leaves out settled, tracked and resolved questions" leaves_out_settled_tracked_and_resolved_questions
it "stops at the limit" stops_at_the_limit
it "skips a question tried recently" skips_a_question_tried_recently
it "brings a question back after the cooldown" brings_a_question_back_after_the_cooldown
it "keeps a parked question out past the cooldown" keeps_a_parked_question_out_past_the_cooldown
it "brings any question back when its text changes" brings_any_question_back_when_its_text_changes
it "lists the questions parked for one reason" lists_the_questions_parked_for_one_reason
it "drops a parked question from the list once it is answered" drops_a_parked_question_from_the_list_once_it_is_answered
it "counts the backlog" counts_the_backlog
it "refuses an unknown question or outcome" refuses_an_unknown_question_or_outcome
it "keeps attempts apart from the extraction state" keeps_attempts_apart_from_the_extraction_state
it "says so when the repo has no questions" says_so_when_the_repo_has_no_questions

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
