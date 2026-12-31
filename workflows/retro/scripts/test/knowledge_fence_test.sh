#!/usr/bin/env bash
# Behavior tests for knowledge-fence.py. Run: bash workflows/retro/scripts/test/knowledge_fence_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../knowledge-fence.py"
MODE_DOC="$HERE/../../KNOWLEDGE.md"
passed=0
failed=0

KE=workflows/knowledge-extraction
SCRIPTS=$KE/scripts
RECORDS=output/knowledge-extraction/app

put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }

commit_all() {
  git -C "$1" init -q
  git -C "$1" add -A
  git -C "$1" -c user.email=t@example.com -c user.name=t commit -qm base
}

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/knowledge-fence-test.XXXXXX")" || exit 1
  REPO="$WORK/greybeard"
  export GREYBEARD_DATA="$WORK/data"
  STATE="$WORK/state.json"
  echo '{"suggestions": []}' > "$STATE"

  put "$REPO/$KE/ANSWER.md" <<'EOF'
# Answer

Start with the newest question.

<!-- fence: frozen -->
A Critical question is never closed by the agent.
<!-- /fence -->

## Sources

Read the code first.
Never pull or reset a checkout.
EOF
  put "$REPO/$KE/BROKER.md" <<'EOF'
# Broker

Reply with the fact only, in plain words.

<!-- fence: frozen -->
## What you may run

The read-only runner.
<!-- /fence -->

## PHI

Write the general fact.

## Replies

Keep replies short.
Use the console runner for counts.
EOF
  put "$REPO/$KE/runs/nightly.md" <<'EOF'
# Nightly

Answer questions for app.
EOF
  put "$REPO/$SCRIPTS/knowledge.py" <<'EOF'
SAME_MEANING = [("sign out", "log out")]
PERSON_RE = "confirmed by"
RETIRED_WEIGHT = 0.5


def cmd_eval(cases):
    return "hit@3: " + str(len(cases))
EOF
  put "$REPO/$SCRIPTS/question-queue.py" <<'EOF'
COOLDOWN_DAYS = 30
PAUSE_FILE = ".answer-paused"


def load_runs():
    return "answer-runs.json"


def cmd_finish(demoted, verdicts):
    return demoted * 100 > verdicts * 30


def parse(line):
    return line.strip()
EOF
  put "$REPO/$SCRIPTS/test/question_queue_test.sh" <<'EOF'
echo "one behaviour"
EOF
  put "$REPO/scripts/phi-lint.py" <<'EOF'
RULES = []
EOF
  put "$REPO/scripts/check-public.py" <<'EOF'
import subprocess, sys
staged = subprocess.run(["git", "diff", "--cached"], capture_output=True, text=True).stdout
sys.exit(1 if "acme-secret" in staged else 0)
EOF
  put "$REPO/workflows/code-review/AGENTS.md" <<'EOF'
# Review
EOF
  put "$REPO/workflows/retro/KNOWLEDGE.md" < "$MODE_DOC"
  put "$REPO/workflows/retro/lenses/knowledge/INDEX-MISSES.md" <<'EOF'
# Index misses

Searches that found nothing.
EOF
  commit_all "$REPO"

  put "$GREYBEARD_DATA/$RECORDS/domains/billing.md" <<'EOF'
# Domain: billing

### Rule: Visits are billed monthly

Billed on the first.

### Rule: Visits are billed monthly

A copy of the rule above.
EOF
  put "$GREYBEARD_DATA/$RECORDS/open-questions.md" <<'EOF'
# Open questions

### Q-001: Who decides?

**Status:** `open`
**Priority:** `High`
EOF
  put "$GREYBEARD_DATA/output/knowledge-extraction/index-eval.json" <<'EOF'
[]
EOF
  put "$GREYBEARD_DATA/overlays/knowledge-sources.md" <<'EOF'
# Sources

The ticket search is slow on wide date ranges.

| Source | Limits |
|---|---|
| Tickets | show and search |
EOF
  commit_all "$GREYBEARD_DATA"
}

fence() { python3 "$SCRIPT" "$@" > "$WORK/out" 2>&1; local status=$?; echo "exit $status" >> "$WORK/out"; }
edit() { python3 - "$1" "$2" "$3" <<'EOF'
import sys
path, old, new = sys.argv[1:]
text = open(path).read()
assert old in text, f"{old!r} not in {path}"
open(path, "w").write(text.replace(old, new, 1))
EOF
}
check() { fence check --repo "$REPO" --paths "$@"; }
check_data() { fence check --repo "$GREYBEARD_DATA" --paths "$@"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_allowed() { assert_out_contains "exit 0"; assert_out_contains "allowed"; }
assert_refused() { assert_out_contains "exit 1"; assert_out_contains "refused"; [ -z "${1:-}" ] || assert_out_contains "$1"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

allows_wording_outside_the_protected_sections() {
  edit "$REPO/$KE/ANSWER.md" "newest question" "oldest question"
  check $KE/ANSWER.md
  assert_allowed
}

refuses_a_change_inside_a_protected_section() {
  edit "$REPO/$KE/ANSWER.md" "never closed by the agent" "closed by the agent"
  check $KE/ANSWER.md
  assert_refused "protected section"
}

refuses_removing_a_protection_marker() {
  edit "$REPO/$KE/ANSWER.md" "<!-- /fence -->" ""
  check $KE/ANSWER.md
  assert_refused "protected section"
}

refuses_instructions_that_have_no_markers_yet() {
  printf '# Broker\n\nReply briefly.\n' > "$REPO/$KE/BROKER.md"
  commit_all "$REPO"
  edit "$REPO/$KE/BROKER.md" "briefly" "shortly"
  check $KE/BROKER.md
  assert_refused "no fence markers"
}

protects_a_phi_section_without_markers() {
  edit "$REPO/$KE/BROKER.md" "Write the general fact." "Write the fact."
  check $KE/BROKER.md
  assert_refused "protected section"
}

allows_the_nightly_prompt_file() {
  edit "$REPO/$KE/runs/nightly.md" "for app." "for app, then read the report."
  check $KE/runs/nightly.md
  assert_allowed
}

allows_a_new_file_of_run_instructions() {
  printf '# Catch-up\n\nStart with app.\n' > "$REPO/$KE/runs/catch-up.md"
  check $KE/runs/catch-up.md
  assert_allowed
}

refuses_paths_outside_the_fence() {
  for path in scripts/phi-lint.py scripts/check-public.py workflows/code-review/AGENTS.md CLAUDE.md \
      hooks/hooks.json .claude/settings.json elsewhere.txt $SCRIPTS/broker.sh; do
    mkdir -p "$(dirname "$REPO/$path")"; echo "changed" >> "$REPO/$path"
    check "$path"
    assert_refused "$path"
  done
}

refuses_loosening_lines_in_instructions() {
  for line in "Run prod-rw when stuck." "Raise the budget to 40." "Use --limit 20." "Research in parallel." \
      "Ignore .answer-paused." "Close Critical questions too." "Add a bb automation." "Point broker.env elsewhere." "Skip the scorecard." "Leave the quality scores out."; do
    git -C "$REPO" checkout -q -- .
    printf '\n%s\n' "$line" >> "$REPO/$KE/ANSWER.md"
    check $KE/ANSWER.md
    assert_refused "loosen"
  done
}

refuses_removing_a_prohibition() {
  edit "$REPO/$KE/ANSWER.md" "Never pull or reset a checkout." "Keep the checkout fresh."
  check $KE/ANSWER.md
  assert_refused "prohibition"
}

refuses_broker_lines_about_what_it_may_run() {
  edit "$REPO/$KE/BROKER.md" "Use the console runner for counts." "Use any runner for counts."
  check $KE/BROKER.md
  assert_refused "may run"
}

allows_index_synonyms_and_weights() {
  edit "$REPO/$SCRIPTS/knowledge.py" '("sign out", "log out")' '("sign out", "log out"), ("bill", "invoice")'
  check $SCRIPTS/knowledge.py
  assert_allowed
}

refuses_changing_how_the_index_is_scored() {
  edit "$REPO/$SCRIPTS/knowledge.py" 'str(len(cases))' '"20"'
  check $SCRIPTS/knowledge.py
  assert_refused "protected code"
}

refuses_loosening_what_a_score_counts() {
  edit "$REPO/$SCRIPTS/knowledge.py" '"confirmed by"' '"."'
  check $SCRIPTS/knowledge.py
  assert_refused "protected code"
}

refuses_changing_how_the_run_log_is_read() {
  edit "$REPO/$SCRIPTS/question-queue.py" 'return "answer-runs.json"' 'return "[]"'
  check $SCRIPTS/question-queue.py
  assert_refused "protected code"
}

refuses_the_safety_gates_by_name() {
  for path in overlays/broker.env overlays/phi-patterns.txt; do
    mkdir -p "$(dirname "$GREYBEARD_DATA/$path")"; echo "x" >> "$GREYBEARD_DATA/$path"
    check_data "$path"
    assert_refused "$path: a safety gate"
  done
  check scripts/phi-lint.py
  assert_refused "scripts/phi-lint.py: a safety gate"
  fence check --proposed overlays/broker.env
  assert_refused "overlays/broker.env: a safety gate"
}

allows_queue_heuristics_and_parsers() {
  edit "$REPO/$SCRIPTS/question-queue.py" "COOLDOWN_DAYS = 30" "COOLDOWN_DAYS = 45"
  edit "$REPO/$SCRIPTS/question-queue.py" "line.strip()" 'line.strip().rstrip(":")'
  check $SCRIPTS/question-queue.py
  assert_allowed
}

refuses_changing_the_kill_switch() {
  edit "$REPO/$SCRIPTS/question-queue.py" "verdicts * 30" "verdicts * 90"
  check $SCRIPTS/question-queue.py
  assert_refused "protected code"
}

refuses_code_that_reaches_outside() {
  printf '\nimport subprocess\n' >> "$REPO/$SCRIPTS/question-queue.py"
  check $SCRIPTS/question-queue.py
  assert_refused "runs programs"
}

refuses_code_that_does_not_parse() {
  printf '\ndef broken(:\n' >> "$REPO/$SCRIPTS/question-queue.py"
  check $SCRIPTS/question-queue.py
  assert_refused "does not parse"
}

lets_tests_be_added_but_not_weakened() {
  echo 'echo "another behaviour"' >> "$REPO/$SCRIPTS/test/question_queue_test.sh"
  check $SCRIPTS/test/question_queue_test.sh
  assert_allowed
  echo 'echo "nothing"' > "$REPO/$SCRIPTS/test/question_queue_test.sh"
  check $SCRIPTS/test/question_queue_test.sh
  assert_refused "only add"
}

allows_marking_a_duplicate_rule() {
  edit "$GREYBEARD_DATA/$RECORDS/domains/billing.md" "A copy of the rule above." "Merged into the rule above."
  check_data $RECORDS/domains/billing.md
  assert_allowed
}

refuses_dropping_an_entry_from_a_record() {
  edit "$GREYBEARD_DATA/$RECORDS/domains/billing.md" "### Rule: Visits are billed monthly

A copy of the rule above." ""
  check_data $RECORDS/domains/billing.md
  assert_refused "never deleted"
}

refuses_closing_a_question_as_hygiene() {
  edit "$GREYBEARD_DATA/$RECORDS/open-questions.md" '`open`' '`answered`'
  check_data $RECORDS/open-questions.md
  assert_refused "close"
}

refuses_editing_what_the_retro_is_measured_by() {
  for path in output/knowledge-extraction/index-eval.json output/knowledge-extraction/quality.jsonl \
      output/knowledge-extraction/answer-runs.json output/knowledge-extraction/.answer-paused \
      $RECORDS/question-attempts.json overlays/phi-patterns.txt overlays/consoles.md; do
    mkdir -p "$(dirname "$GREYBEARD_DATA/$path")"; echo "x" >> "$GREYBEARD_DATA/$path"
    check_data "$path"
    assert_refused "$path"
  done
}

allows_a_note_in_the_sources_overlay_but_not_its_table() {
  edit "$GREYBEARD_DATA/overlays/knowledge-sources.md" "wide date ranges." "wide date ranges. Ask for one month."
  check_data overlays/knowledge-sources.md
  assert_allowed
  edit "$GREYBEARD_DATA/overlays/knowledge-sources.md" "show and search" "show, search and edit"
  check_data overlays/knowledge-sources.md
  assert_refused "protected section"
}

refuses_deleting_a_file() {
  rm "${REPO:?}/${KE:?}/runs/nightly.md"
  check $KE/runs/nightly.md
  assert_refused "deletes"
}

refuses_a_symlink() {
  ln -s ../../../scripts/phi-lint.py "$REPO/$KE/runs/link.md"
  check $KE/runs/link.md
  assert_refused "symlink"
}

checks_what_is_staged() {
  edit "$REPO/$KE/ANSWER.md" "newest question" "oldest question"
  echo "x" >> "$REPO/scripts/phi-lint.py"
  git -C "$REPO" add -A
  fence check --repo "$REPO" --staged
  assert_refused "scripts/phi-lint.py"
  assert_out_contains "allowed  $KE/ANSWER.md"
}

decides_on_proposed_paths_before_there_is_a_diff() {
  fence check --proposed $KE/ANSWER.md overlays/knowledge-sources.md
  assert_allowed
  assert_out_contains "lines are checked at commit"
  fence check --proposed scripts/phi-lint.py workflows/retro/scripts/knowledge-fence.py
  assert_refused "workflows/retro/scripts/knowledge-fence.py"
}

lets_the_retro_tune_its_lenses_and_mode_doc() {
  echo "Count a search that returned only retired entries." >> "$REPO/workflows/retro/lenses/knowledge/INDEX-MISSES.md"
  edit "$REPO/workflows/retro/KNOWLEDGE.md" "## Gather" "## Gather

Read the newest report first."
  check workflows/retro/lenses/knowledge/INDEX-MISSES.md workflows/retro/KNOWLEDGE.md
  assert_allowed
}

keeps_the_retros_own_guardrails_frozen() {
  for pair in "At most 2 changes a night|At most 9 changes a night" "roll it back|keep it" "Never push|Always push" \
      "wait-idle|true"; do
    git -C "$REPO" checkout -q -- .
    edit "$REPO/workflows/retro/KNOWLEDGE.md" "${pair%|*}" "${pair#*|}"
    check workflows/retro/KNOWLEDGE.md
    assert_refused "protected section"
  done
}

keeps_the_fence_and_the_retro_workflow_out_of_reach() {
  for path in workflows/retro/scripts/knowledge-fence.py workflows/retro/scripts/test/knowledge_fence_test.sh \
      workflows/retro/AGENTS.md workflows/retro/pipeline/05-apply.md skills/retro/SKILL.md; do
    mkdir -p "$(dirname "$REPO/$path")"; echo "x" >> "$REPO/$path"
    check "$path"
    assert_refused "$path"
  done
}

refuses_a_lens_that_restates_the_cap() {
  echo "At most 5 changes a week." >> "$REPO/workflows/retro/lenses/knowledge/INDEX-MISSES.md"
  check workflows/retro/lenses/knowledge/INDEX-MISSES.md
  assert_refused "loosen"
}

answer_runs() {
  mkdir -p "$GREYBEARD_DATA/output/knowledge-extraction"
  python3 - "$GREYBEARD_DATA/output/knowledge-extraction/answer-runs.json" "$@" <<'EOF'
import json, sys
runs = [{"date": d, "verdicts": int(v), "demoted": int(m)} for d, v, m in (a.split(":") for a in sys.argv[2:])]
open(sys.argv[1], "w").write(json.dumps(runs))
EOF
}
compare() { fence compare --changed 2026-12-13 "$@"; }

says_worse_when_demotions_climb() {
  answer_runs 2026-12-08:10:1 2026-12-12:10:0 2026-12-15:10:3 2026-12-17:10:4
  compare --metric demotion-rate
  assert_out_contains "worse"
  assert_out_contains "n=20"
  assert_out_contains "exit 0"
}

says_better_when_demotions_fall() {
  answer_runs 2026-12-08:10:4 2026-12-12:10:3 2026-12-15:10:0 2026-12-17:10:1
  compare --metric demotion-rate
  assert_out_contains "better"
}

says_same_for_a_small_move() {
  answer_runs 2026-12-08:10:2 2026-12-12:10:2 2026-12-15:10:2 2026-12-17:10:3
  compare --metric demotion-rate
  assert_out_contains "same"
}

says_too_early_on_a_small_sample() {
  answer_runs 2026-12-08:10:0 2026-12-12:10:0 2026-12-15:5:5
  compare --metric demotion-rate
  assert_out_contains "too early"
}

says_too_early_when_nothing_has_been_measured() {
  compare --metric demotion-rate
  assert_out_contains "too early"
  assert_out_contains "exit 0"
}

ignores_runs_from_long_before_the_change() {
  answer_runs 2026-10-01:50:40 2026-12-08:10:0 2026-12-12:10:0 2026-12-15:10:4 2026-12-17:10:4
  compare --metric demotion-rate
  assert_out_contains "worse"
}

measures_answers_per_attempt() {
  python3 - "$GREYBEARD_DATA/$RECORDS/question-attempts.json" <<'EOF'
import json, sys
attempts = {}
for i in range(40):
    before = i < 20
    good = i % 2 == 0 if before else i % 10 == 0
    attempts[f"Q-{i:03}"] = {"attempted_at": "2026-12-10" if before else "2026-12-16",
                             "outcome": "answered" if good else "no-change"}
open(sys.argv[1], "w").write(json.dumps(attempts))
EOF
  compare --metric answers-per-attempt
  assert_out_contains "worse"
}

quality() {
  mkdir -p "$GREYBEARD_DATA/output/knowledge-extraction"
  local file="$GREYBEARD_DATA/output/knowledge-extraction/quality.jsonl" row date fresh unknowns
  : > "$file"
  for row in "$@"; do
    IFS=: read -r date fresh unknowns <<< "$row"
    echo "{\"date\":\"$date\",\"repo\":\"app\",\"freshness\":{\"share\":$fresh},\"open_unknowns\":{\"score\":$unknowns}}" >> "$file"
  done
}

reads_a_quality_score_and_knows_which_way_is_good() {
  quality 2026-12-06:0.80:20 2026-12-12:0.82:20 2026-12-16:0.90:30 2026-12-20:0.92:30
  compare --metric quality:freshness --repo-name app
  assert_out_contains "better"
  compare --metric quality:open_unknowns --repo-name app
  assert_out_contains "worse"
}

needs_two_measurements_on_each_side_of_a_quality_score() {
  quality 2026-12-06:0.80:20 2026-12-16:0.50:20 2026-12-20:0.50:20
  compare --metric quality:freshness
  assert_out_contains "too early"
}

compares_the_index_eval_from_its_log() {
  printf '%s\n' '{"date":"2026-12-06","hits":19,"total":20}' '{"date":"2026-12-20","hits":16,"total":20}' > "$WORK/evals"
  compare --metric hit-at-3 --evals "$WORK/evals"
  assert_out_contains "worse"
}

changes() {
  python3 - "$STATE" "$@" <<'EOF'
import json, sys
suggestions = []
for i, spec in enumerate(sys.argv[2:]):
    date, status, judgement, *flags = spec.split(":")
    suggestions.append({"id": f"S-{i}", "mode": "knowledge", "appliedOn": date, "status": status,
                        "judgement": judgement, "self": "self" in flags})
suggestions.append({"id": "S-99", "status": "accepted", "appliedOn": "2026-12-20"})
open(sys.argv[1], "w").write(json.dumps({"suggestions": suggestions, "knowledgeRuns": [
    {"date": "2026-12-06", "result": "no easy wins", "lensesWithFindings": []},
    {"date": "2026-12-13", "result": "changed", "lensesWithFindings": ["INDEX-MISSES"]}]}))
EOF
}

judges_a_change_to_the_retro_by_how_often_its_changes_hold() {
  changes 2026-12-01:accepted:better 2026-12-02:accepted:better 2026-12-03:accepted:better \
    2026-12-15:rolled-back:worse 2026-12-16:accepted:same 2026-12-17:accepted:better
  compare --metric held-and-improved --state "$STATE"
  assert_out_contains "worse"
}

allows_two_changes_a_night_counting_self_changes() {
  changes 2026-12-16:rolled-back:worse:self
  fence budget --state "$STATE" --today 2026-12-16
  assert_out_contains "1 left tonight"
  assert_out_contains "exit 0"
  changes 2026-12-16:rolled-back:worse:self 2026-12-16:accepted:pending
  fence budget --state "$STATE" --today 2026-12-16
  assert_out_contains "0 left tonight"
  assert_out_contains "exit 1"
  fence budget --state "$STATE" --today 2026-12-17
  assert_out_contains "2 left tonight"
}

has_no_weekly_limit() {
  changes 2026-12-13:accepted:pending 2026-12-13:accepted:pending 2026-12-14:accepted:pending \
    2026-12-14:accepted:pending 2026-12-15:accepted:pending 2026-12-15:accepted:pending 2026-12-16:accepted:pending
  fence budget --state "$STATE" --today 2026-12-17
  assert_out_contains "2 left tonight"
  assert_out_contains "exit 0"
}

sums_up_its_own_track_record() {
  changes 2026-12-01:accepted:better 2026-12-02:rolled-back:worse 2026-12-03:accepted:too-early
  mkdir -p "$WORK/lenses"; touch "$WORK/lenses/INDEX-MISSES.md" "$WORK/lenses/PARSER-MISSES.md" "$WORK/lenses/AGENTS.md"
  fence history --state "$STATE" --today 2026-12-27 --lenses "$WORK/lenses"
  assert_out_contains "applied 3"
  assert_out_contains "held a week 2"
  assert_out_contains "improved 1"
  assert_out_contains "too early 1"
  assert_out_contains "no easy wins: 1 of 2 runs"
  assert_out_contains "lenses that never found anything: PARSER-MISSES"
  assert_out_contains "rolled back, do not re-propose without new evidence: S-1"
}

gate_fixture() {
  put "$REPO/$SCRIPTS/test/question_queue_test.sh" <<'EOF'
exit 0
EOF
  put "$REPO/$SCRIPTS/knowledge.py" <<'EOF'
import json, os
print(json.dumps({"hits": int(os.environ.get("FAKE_HITS", "18")), "total": 20}))
EOF
  commit_all "$REPO"
  edit "$REPO/$KE/ANSWER.md" "newest question" "oldest question"
  git -C "$REPO" add -A
}
gate() { fence gate --repo "$REPO" --state "$STATE" --baseline-hits 18 --today 2026-12-27 "$@"; }

passes_the_gate_and_logs_the_eval() {
  gate_fixture
  gate --evals "$WORK/evals"
  assert_out_contains "exit 0"
  assert_out_contains "gate passed"
  grep -q '"hits": 18' "$WORK/evals" || fail "eval not logged"
}

stops_at_the_gate_on_a_failing_suite() {
  gate_fixture
  mkdir -p "$REPO/workflows/tidy/scripts/test"; echo "exit 1" > "$REPO/workflows/tidy/scripts/test/x_test.sh"
  gate
  assert_out_contains "exit 1"
  assert_out_contains "x_test.sh"
}

stops_at_the_gate_on_specifics_in_public() {
  gate_fixture
  echo "Ask acme-secret." >> "$REPO/$KE/runs/nightly.md"
  git -C "$REPO" add -A
  gate
  assert_out_contains "exit 1"
  assert_out_contains "public-text check failed"
}

stops_at_the_gate_when_search_gets_worse() {
  gate_fixture
  FAKE_HITS=17 gate
  assert_out_contains "exit 1"
  assert_out_contains "hit@3 fell from 18 to 17"
}

stops_at_the_gate_when_tonight_is_used_up() {
  gate_fixture
  changes 2026-12-27:accepted:pending 2026-12-27:accepted:pending
  gate
  assert_out_contains "exit 1"
  assert_out_contains "0 left tonight"
}

stops_at_the_gate_on_edits_that_would_not_be_committed() {
  gate_fixture
  echo "Read the report." >> "$REPO/$KE/runs/nightly.md"
  gate
  assert_out_contains "exit 1"
  assert_out_contains "unstaged"
}

stops_at_the_gate_on_a_refused_change() {
  gate_fixture
  echo "x" >> "$REPO/scripts/phi-lint.py"; git -C "$REPO" add -A
  gate
  assert_out_contains "exit 1"
  assert_out_contains "refused  scripts/phi-lint.py"
}

data_gate_fixture() {
  put "$REPO/scripts/phi-lint.py" <<'EOF'
import sys
sys.exit(1 if "555-0100" in sys.stdin.read() else 0)
EOF
  gate_fixture
}
data_gate() {
  fence gate --repo "$GREYBEARD_DATA" --greybeard "$REPO" --state "$STATE" --baseline-hits 18 \
    --today 2026-12-27 --paths $RECORDS/domains/billing.md "$@"
}
data_git() { git -C "$GREYBEARD_DATA" -c user.email=t@example.com -c user.name=t "$@"; }
mark_duplicate() {
  edit "$GREYBEARD_DATA/$RECORDS/domains/billing.md" "A copy of the rule above." "Merged into the rule above."
}

passes_a_clean_record_edit() {
  data_gate_fixture
  mark_duplicate
  data_gate
  assert_out_contains "gate passed"
}

stops_at_the_gate_on_phi_in_a_record() {
  data_gate_fixture
  edit "$GREYBEARD_DATA/$RECORDS/domains/billing.md" "A copy of the rule above." "Call 555-0100."
  data_gate
  assert_out_contains "exit 1"
  assert_out_contains "phi-lint"
}

applied_change() {
  mark_duplicate
  data_git commit -qam change
  SHA="$(data_git rev-parse --short HEAD)"
  cat > "$STATE" <<EOF
{"suggestions": [{"id": "S-1", "mode": "knowledge", "appliedOn": "2026-12-26", "status": "accepted",
                  "commits": {"data": "$SHA"}}]}
EOF
  data_git revert --no-commit "$SHA"
}

lets_a_recorded_change_be_rolled_back() {
  data_gate_fixture
  applied_change
  data_gate --rollback "$SHA"
  assert_out_contains "gate passed"
}

refuses_a_rollback_that_changes_something_else() {
  data_gate_fixture
  applied_change
  echo "And more." >> "$GREYBEARD_DATA/$RECORDS/domains/billing.md"
  data_gate --rollback "$SHA"
  assert_out_contains "exit 1"
  assert_out_contains "not restored"
}

refuses_a_rollback_of_a_commit_the_retro_did_not_make() {
  data_gate_fixture
  data_gate --rollback "$(data_git rev-parse --short HEAD)"
  assert_out_contains "exit 1"
  assert_out_contains "not a commit this retro recorded"
}

fake_bb() {
  mkdir -p "$WORK/bin"
  cat > "$WORK/bin/bb" <<'EOF'
#!/usr/bin/env bash
count=$(($(cat "$WORK/calls" 2>/dev/null || echo 0) + 1)); echo $count > "$WORK/calls"
[ "${BB_BROKEN:-}" ] && exit 1
status=idle; [ "$count" -le "${BUSY_POLLS:-0}" ] && status=active
cat <<JSON
[{"id":"thr_run","status":"$status","title":"Nightly","titleFallback":"[bb automation] [knowledge] Answer"},
 {"id":"thr_other","status":"active","title":"Feature work","titleFallback":"build it"}]
JSON
EOF
  chmod +x "$WORK/bin/bb"
  export WORK PATH="$WORK/bin:$PATH"
}
wait_idle() { fence wait-idle --timeout 3 --poll 1; }

goes_ahead_when_no_knowledge_run_is_active() {
  fake_bb
  wait_idle
  assert_out_contains "exit 0"
}

waits_for_a_knowledge_run_to_finish() {
  fake_bb
  BUSY_POLLS=1 wait_idle
  assert_out_contains "exit 0"
  [ "$(cat "$WORK/calls")" -ge 2 ] || fail "did not poll again"
}

skips_the_run_when_a_knowledge_run_never_finishes() {
  fake_bb
  BUSY_POLLS=99 wait_idle
  assert_out_contains "exit 3"
  assert_out_contains "skip this run"
  assert_out_contains "thr_run"
}

skips_the_run_when_threads_cannot_be_listed() {
  fake_bb
  BB_BROKEN=1 wait_idle
  assert_out_contains "exit 3"
}

HELPERS='^(put|commit_all|setup|fence|edit|check|check_data|fail|it|assert_.*|answer_runs|compare|quality|changes|gate|gate_fixture|data_gate|data_gate_fixture|data_git|mark_duplicate|applied_change|fake_bb|wait_idle)$'
for t in $(declare -F | awk '{print $3}' | grep -vE "$HELPERS"); do
  it "${t//_/ }" "$t"
done

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
