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

queue_file() {
  local repo_dir="$GREYBEARD_DATA/output/knowledge-extraction/$1/broker-queue"
  mkdir -p "$repo_dir"
  printf 'request: %s\nquestion: %s\nqueued: %s\nneed: how many?\nsources: production app\n' "$2" "$2" "$3" > "$repo_dir/$2.md"
}
second_repo() {
  mkdir -p "$GREYBEARD_DATA/output/knowledge-extraction/web"
  printf '## Web\n\n### Q-WEB-001: Banner\n\n**Priority:** `Low`\n**Status:** `answered (agent, unreviewed)`\n\n### Q-WEB-002: Footer\n\n**Priority:** `Low`\n**Status:** `open`\n' \
    > "$GREYBEARD_DATA/output/knowledge-extraction/web/open-questions.md"
}

stores_what_settled_a_question_and_what_was_tried() {
  queue record app Q-CLMS-003 partial --settled-by tracker --sources-tried code,history,tracker --today 2026-12-01
  queue record app Q-CLMS-003 no-change --sources-tried code,tickets --today 2026-12-02
  python3 - "$KB/question-attempts.json" > "$WORK/out" <<'EOF'
import json, sys
a = json.load(open(sys.argv[1]))["Q-CLMS-003"]
print("settled_by=%s" % a.get("settled_by"))
print("sources_tried=%s" % ",".join(a["sources_tried"]))
EOF
  assert_out_contains "settled_by=None"
  assert_out_contains "sources_tried=code,history,tickets,tracker"
  queue record app Q-017 answered --settled-by code --today 2026-12-02
  grep -q '"settled_by": "code"' "$KB/question-attempts.json" || fail "settled_by not stored"
}

brings_back_parked_questions_that_never_tried_a_new_source() {
  queue record app Q-CLMS-003 needs-person --sources-tried code,tracker --today 2026-12-01
  queue record app Q-017 needs-data --sources-tried code,docs --today 2026-12-01
  queue record app Q-CLMS-001 no-change --sources-tried code --today 2026-12-01
  queue next app --source-added docs --today 2026-12-02
  assert_ids "Q-CLMS-003 Q-CLMS-004 Q-019"
}

brings_back_questions_waiting_on_data_when_asked() {
  queue record app Q-CLMS-003 needs-person --today 2026-12-01
  queue record app Q-017 needs-data --today 2026-12-01
  queue next app --with-parked needs-data --today 2026-12-02
  assert_out_contains "Q-017"
  assert_out_lacks "Q-CLMS-003"
}

leaves_a_question_that_is_still_queued_to_the_queue() {
  queue record app Q-017 needs-data --today 2026-12-01
  queue_file app Q-017 2026-12-01
  queue next app --with-parked needs-data --today 2026-12-02
  assert_out_lacks "Q-017"
}

reads_a_priority_with_a_reason_after_it() {
  printf '\n## More\n\n### Q-CLMS-009: Explained\n\n**Priority:** Critical (if the flag is on)\n**Status:** `open`\n**Audience:** Engineering — current team (with Compliance input)\n' >> "$KB/open-questions.md"
  queue next app --limit 2 --max-reserved 2
  assert_ids "Q-CLMS-003 Q-CLMS-009"
  assert_out_contains "with Compliance input"
}

ignores_a_question_heading_inside_a_code_fence() {
  printf '\n## More\n\n```\n### Q-CLMS-777: an example\n**Status:** `open`\n```\n' >> "$KB/open-questions.md"
  queue next app
  assert_out_lacks "Q-CLMS-777"
}

reports_the_broker_queue() {
  queue status app
  assert_out_contains "broker queue: 0"
  queue_file app Q-017 2026-12-09
  queue_file app Q-CLMS-003 2026-12-03
  mkdir -p "$KB/broker-queue/done"
  echo "request: Q-019" > "$KB/broker-queue/done/Q-019.md"
  queue status app
  assert_out_contains "broker queue: 2 (oldest 2026-12-03)"
}

reports_every_repo_when_none_is_named() {
  second_repo
  queue_file web Q-WEB-002 2026-12-04
  queue status
  assert_out_contains "## app"
  assert_out_contains "## web"
  assert_out_contains "broker queue: 1 (oldest 2026-12-04)"
}

lists_queued_requests_oldest_first_across_repos() {
  second_repo
  queue_file app Q-CLMS-003 2026-12-09
  queue_file web Q-WEB-002 2026-12-04
  queue_file app Q-CLMS-002 2026-12-06
  queue queued
  [ "$(cut -f1-4 "$WORK/out" | grep '^2026' | tr '\t\n' '  ')" = "2026-12-04 web Q-WEB-002 open 2026-12-06 app Q-CLMS-002 closed 2026-12-09 app Q-CLMS-003 open " ] ||
    fail "wrong order or state"
  assert_out_contains "$KB/broker-queue/Q-CLMS-003.md"
  queue queued web
  assert_out_lacks "Q-CLMS-003"
}

is_not_paused_until_something_pauses_it() {
  queue paused
  assert_out_contains "exit 0"
  queue pause all "too many demotions" --today 2026-12-01
  queue paused
  assert_out_contains "2026-12-01: too many demotions"
  assert_out_contains "exit 1"
  queue paused app
  assert_out_contains "exit 1"
  [ -f "$GREYBEARD_DATA/output/knowledge-extraction/.answer-paused" ] || fail "no pause file"
}

can_pause_one_repo() {
  second_repo
  queue pause web "bad records"
  queue paused app
  assert_out_contains "exit 0"
  queue paused web
  assert_out_contains "bad records"
  assert_out_contains "exit 1"
  queue paused
  assert_out_contains "exit 1"
}

keeps_the_first_reason_when_paused_again() {
  queue pause all "first"
  queue pause all "second"
  queue paused
  assert_out_contains "first"
  assert_out_contains "second"
}

refuses_to_pause_a_repo_that_does_not_exist() {
  queue pause nowhere "typo"
  assert_out_contains "exit 2"
  queue paused
  assert_out_contains "exit 0"
}

lets_a_run_with_few_demotions_carry_on() {
  queue finish --verdicts 10 --demoted 3 --today 2026-12-01
  assert_out_contains "exit 0"
  queue paused
  assert_out_contains "exit 0"
  queue finish --verdicts 0 --demoted 0 --today 2026-12-02
  assert_out_contains "exit 0"
}

pauses_every_run_after_too_many_demotions() {
  queue finish --verdicts 5 --demoted 2 --today 2026-12-01
  assert_out_contains "exit 1"
  queue paused app
  assert_out_contains "2 of 5 verdicts demoted"
  assert_out_contains "exit 1"
}

refuses_more_demotions_than_verdicts() {
  queue finish --verdicts 1 --demoted 2
  assert_out_contains "exit 2"
}

prints_the_scorecard() {
  second_repo
  queue record app Q-CLMS-003 needs-person --today 2026-12-10
  queue_file app Q-017 2026-12-09
  queue finish --verdicts 10 --demoted 4 --broker off --today 2026-11-01
  queue finish --verdicts 8 --demoted 1 --refusals 1 --broker on --today 2026-12-10
  queue finish --verdicts 2 --demoted 1 --broker off --today 2026-12-11
  queue status --scorecard --today 2026-12-13
  assert_out_contains "## Scorecard 2026-12-13"
  assert_out_contains "app: open 5 (never tried 4, needs-person 1)"
  assert_out_contains "web: open 1 (never tried 1)"
  assert_out_contains "agent answers awaiting review: 1 (web Q-WEB-001)"
  assert_out_contains "demotion rate, last 14 days: 20% (2 of 10 verdicts)"
  assert_out_contains "phi-lint refusals, last 14 days: 1"
  assert_out_contains "runs signed in, last 14 days: 1 of 2"
  assert_out_contains "broker queue: app 1 (oldest 2026-12-09)"
  assert_out_contains "paused: 2026-11-01"
}

says_when_the_scorecard_has_no_runs_to_rate() {
  queue status --scorecard --today 2026-12-13
  assert_out_contains "demotion rate, last 14 days: not recorded"
  assert_out_contains "broker queue: empty"
  assert_out_contains "paused: no"
}

takes_at_most_one_question_only_a_person_may_close() {
  printf '\n## Legal\n\n### Q-LGL-001: Second critical\n\n**Priority:** `Critical`\n**Status:** `open`\n**Audience:** Product\n\n### Q-LGL-002: Legal high\n\n**Priority:** `High`\n**Status:** `open`\n**Audience:** Legal/Compliance\n' >> "$KB/open-questions.md"
  queue next app --limit 3
  assert_ids "Q-CLMS-003 Q-CLMS-004 Q-017"
  queue next app --limit 3 --max-reserved 2
  assert_ids "Q-CLMS-003 Q-LGL-001 Q-CLMS-004"
  queue next app
  assert_out_contains "Q-LGL-001"
  assert_out_contains "Q-LGL-002"
}

with_defects() {
  python3 - "$KB/open-questions.md" <<'EOF'
import sys
path = sys.argv[1]
text = open(path).read()
notes = {
    "**Audience:** Engineering\n": "\n- **Likely defect (agent, 2027-01-02, critical, confirmed in production):** members on ended plans still see their card.\n",
    "Should paper stop for dependents?\n": "\n**Likely defect (agent, 2026-12-31, low):** a retired report keeps alerting.\n",
    "**Status:** `answered`\n": "\n> - **Likely defect (agent, 2026-12-30, high):** refunds post twice for a cancelled plan.\n",
    "Is the welcome drip meant to skip trial accounts?\n": "- **Likely defect (agent, 2026-12-29, low reach):** the drip skips nobody.\n",
}
for anchor, note in notes.items():
    text = text.replace(anchor, anchor + note, 1)
open(path, "w").write(text)
EOF
  mkdir -p "$GREYBEARD_DATA/output/knowledge-extraction/web"
  printf '## Web\n\n### Q-WEB-002: Footer\n\n**Priority:** `Low`\n**Status:** `open`\n\n**Likely defect (agent, 2027-01-01, medium):** the footer links to a dead page.\n\n```\n**Likely defect (agent, <date>, <severity>):** example in a fence\n```\n' \
    > "$GREYBEARD_DATA/output/knowledge-extraction/web/open-questions.md"
}

lists_likely_defects_most_severe_first_across_repos() {
  with_defects
  queue defects
  assert_out_contains "# 5 likely defects (critical 1, high 1, medium 1, low 1, unrated 1)"
  assert_ids "Q-CLMS-003 Q-CLMS-002 Q-WEB-002 Q-CLMS-001 Q-017"
  assert_out_contains "$(printf 'Q-CLMS-003\tcritical\t2027-01-02\tapp\topen\tconfirmed in production\tmembers on ended plans still see their card.')"
  assert_out_lacks "example in a fence"
  assert_out_contains "exit 0"
}

keeps_a_defect_whose_question_was_answered() {
  with_defects
  queue defects app
  assert_out_contains "$(printf 'Q-CLMS-002\thigh\t2026-12-30\tapp\tanswered')"
}

shows_an_untagged_defect_as_unrated() {
  with_defects
  queue defects app
  assert_out_contains "$(printf 'Q-017\tunrated\t2026-12-29\tapp\topen\tlow reach\tthe drip skips nobody.')"
}

lists_only_defects_at_or_above_a_severity() {
  with_defects
  queue defects --min high
  assert_ids "Q-CLMS-003 Q-CLMS-002 Q-017"
}

lists_only_defects_noted_since_a_date() {
  with_defects
  queue defects --since 2027-01-01 --min critical
  assert_ids "Q-CLMS-003"
  queue defects --since 2027-01-03 --min critical
  assert_out_contains "# 0 likely defects"
}

counts_defects_in_the_scorecard() {
  with_defects
  queue status --scorecard --today 2027-01-02
  assert_out_contains "likely defects: 5 (critical 1, high 1, medium 1, low 1, unrated 1)"
}

it "lists open questions, highest priority first" lists_open_questions_highest_priority_first
it "takes at most one question only a person may close" takes_at_most_one_question_only_a_person_may_close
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
it "stores what settled a question and what was tried" stores_what_settled_a_question_and_what_was_tried
it "brings back parked questions that never tried a new source" brings_back_parked_questions_that_never_tried_a_new_source
it "brings back questions waiting on data when asked" brings_back_questions_waiting_on_data_when_asked
it "leaves a question that is still queued to the queue" leaves_a_question_that_is_still_queued_to_the_queue
it "reads a priority with a reason after it" reads_a_priority_with_a_reason_after_it
it "ignores a question heading inside a code fence" ignores_a_question_heading_inside_a_code_fence
it "reports the broker queue" reports_the_broker_queue
it "reports every repo when none is named" reports_every_repo_when_none_is_named
it "lists queued requests oldest first across repos" lists_queued_requests_oldest_first_across_repos
it "is not paused until something pauses it" is_not_paused_until_something_pauses_it
it "can pause one repo" can_pause_one_repo
it "keeps the first reason when paused again" keeps_the_first_reason_when_paused_again
it "refuses to pause a repo that does not exist" refuses_to_pause_a_repo_that_does_not_exist
it "lets a run with few demotions carry on" lets_a_run_with_few_demotions_carry_on
it "pauses every run after too many demotions" pauses_every_run_after_too_many_demotions
it "refuses more demotions than verdicts" refuses_more_demotions_than_verdicts
it "prints the scorecard" prints_the_scorecard
it "says when the scorecard has no runs to rate" says_when_the_scorecard_has_no_runs_to_rate

it "lists likely defects, most severe first, across repos" lists_likely_defects_most_severe_first_across_repos
it "keeps a defect whose question was answered" keeps_a_defect_whose_question_was_answered
it "shows an untagged defect as unrated" shows_an_untagged_defect_as_unrated
it "lists only defects at or above a severity" lists_only_defects_at_or_above_a_severity
it "lists only defects noted since a date" lists_only_defects_noted_since_a_date
it "counts defects in the scorecard" counts_defects_in_the_scorecard

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
