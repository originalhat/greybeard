#!/usr/bin/env bash
# Behavior tests for ticket-harvest.py. Run: bash workflows/knowledge-extraction/scripts/test/ticket_harvest_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../ticket-harvest.py"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/ticket-harvest-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  export BB_THREAD_ID="thr_self"
  KE="$GREYBEARD_DATA/output/knowledge-extraction"
  RUNS="$KE/ticket-harvests.json"
  mkdir -p "$KE/app" "$KE/web" "$GREYBEARD_DATA/overlays" "$WORK/bin"
  export PATH="$WORK/bin:$PATH"

  echo '{"repo":"app","last_extracted_sha":"abc","thread_harvests":{"thr_1":{"taken":2}}}' > "$KE/app/.extraction-state.json"
  printf 'BROKER_PROVIDER=approved-provider\nBROKER_MODEL=some-model\n' > "$GREYBEARD_DATA/overlays/broker.env"
  thread_on approved-provider
}

thread_on() {
  printf '#!/usr/bin/env bash\necho %s\n' "'[{\"id\":\"thr_self\",\"providerId\":\"$1\"}]'" > "$WORK/bin/bb"
  chmod +x "$WORK/bin/bb"
}

run() { python3 "$SCRIPT" "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }
json() {
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2:]: d = d[k]
print(d)' "$@"
}
count() {
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2:]: d = d[k]
print(len(d))' "$@"
}

fail() {
  echo "    $1"
  [ -f "$WORK/out" ] && sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_eq() { [ "$1" = "$2" ] || fail "expected [$2] but got [$1]"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
  rm -rf "${WORK:-/nonexistent}"
}

opens_the_gate_on_the_approved_provider() {
  run gate
  assert_out_contains "exit 0"
}

shuts_the_gate_on_any_other_provider() {
  thread_on other-provider
  run gate
  assert_out_contains "not on the PHI-approved provider"
  assert_out_contains "exit 1"
}

shuts_the_gate_when_the_provider_cannot_be_read() {
  printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/bin/bb"
  run gate
  assert_out_contains "exit 1"
}

shuts_the_gate_outside_a_bb_thread() {
  unset BB_THREAD_ID
  run gate
  assert_out_contains "exit 1"
}

shuts_the_gate_when_no_provider_is_configured() {
  rm "$GREYBEARD_DATA/overlays/broker.env"
  run gate
  assert_out_contains "exit 1"
}

harvests_a_ticket_it_has_not_seen() {
  run check OPS-1477 --resolved-at 2026-12-01T10:00:00Z
  assert_out_contains "new"
  assert_out_contains "exit 0"
}

skips_a_ticket_already_harvested_at_that_resolution() {
  run record OPS-1477 --resolved-at 2026-12-01T10:00:00Z
  run check OPS-1477 --resolved-at 2026-12-01T10:00:00Z
  assert_out_contains "handled"
  assert_out_contains "exit 1"
}

harvests_again_after_a_later_resolution() {
  run record OPS-1477 --resolved-at 2026-12-01T10:00:00Z
  run check OPS-1477 --resolved-at 2026-12-05T10:00:00Z
  assert_out_contains "again, last resolved 2026-12-01T10:00:00Z"
  assert_out_contains "exit 0"
}

compares_resolution_times_across_offsets() {
  run record OPS-1477 --resolved-at 2026-12-01T10:00:00.000-0600
  run check OPS-1477 --resolved-at 2026-12-01T16:00:00Z
  assert_out_contains "handled"
}

reads_the_key_from_a_ticket_url() {
  run record https://acme.example/browse/OPS-1477 --resolved-at 2026-12-01T10:00:00Z
  assert_eq "$(json "$RUNS" OPS-1477 resolved_at)" "2026-12-01T10:00:00Z"
  run check "https://acme.example/browse/OPS-1477?focusedCommentId=9" --resolved-at 2026-12-01T10:00:00Z
  assert_out_contains "handled"
}

records_a_ticket_that_yielded_nothing_in_the_run_wide_file_only() {
  cp "$KE/app/.extraction-state.json" "$WORK/before"
  run record OPS-1477 --resolved-at 2026-12-01T10:00:00Z
  assert_eq "$(json "$RUNS" OPS-1477 taken)" "0"
  cmp -s "$WORK/before" "$KE/app/.extraction-state.json" || fail "expected the repo state to be untouched"
  assert_out_contains "output/knowledge-extraction/ticket-harvests.json"
}

records_each_touched_repo_and_keeps_the_rest_of_its_state() {
  run record OPS-1477 --resolved-at 2026-12-01T10:00:00Z --taken app=2 --taken web=1
  assert_eq "$(json "$KE/app/.extraction-state.json" ticket_harvests OPS-1477 taken)" "2"
  assert_eq "$(json "$KE/app/.extraction-state.json" ticket_harvests OPS-1477 resolved_at)" "2026-12-01T10:00:00Z"
  assert_eq "$(json "$KE/app/.extraction-state.json" last_extracted_sha)" "abc"
  assert_eq "$(json "$KE/app/.extraction-state.json" thread_harvests thr_1 taken)" "2"
  assert_eq "$(json "$KE/web/.extraction-state.json" ticket_harvests OPS-1477 taken)" "1"
  assert_eq "$(json "$RUNS" OPS-1477 taken)" "3"
  assert_out_contains "output/knowledge-extraction/app/.extraction-state.json"
  assert_out_contains "output/knowledge-extraction/web/.extraction-state.json"
}

writes_nothing_for_a_repo_without_a_knowledge_base() {
  run record OPS-1477 --resolved-at 2026-12-01T10:00:00Z --taken app=2 --taken nope=1
  assert_out_contains "exit 2"
  [ ! -e "$RUNS" ] || fail "expected no run-wide file"
  [ ! -e "$KE/nope" ] || fail "expected no knowledge base to be created"
}

keeps_every_ticket_when_threads_record_at_once() {
  for n in 1 2 3 4 5 6 7 8; do
    python3 "$SCRIPT" record "OPS-$n" --resolved-at 2026-12-01T10:00:00Z --taken app=1 >/dev/null 2>&1 &
  done
  wait
  assert_eq "$(count "$RUNS")" "8"
  assert_eq "$(count "$KE/app/.extraction-state.json" ticket_harvests)" "8"
}

never_overwrites_a_state_file_it_cannot_read() {
  echo '{broken' > "$RUNS"
  run record OPS-1477 --resolved-at 2026-12-01T10:00:00Z
  assert_out_contains "exit 2"
  assert_eq "$(cat "$RUNS")" "{broken"
}

refuses_a_ticket_or_time_it_cannot_read() {
  run check "the ticket" --resolved-at 2026-12-01T10:00:00Z
  assert_out_contains "exit 2"
  run check OPS-1477 --resolved-at yesterday
  assert_out_contains "exit 2"
}

it "opens the gate on the approved provider" opens_the_gate_on_the_approved_provider
it "shuts the gate on any other provider" shuts_the_gate_on_any_other_provider
it "shuts the gate when the provider cannot be read" shuts_the_gate_when_the_provider_cannot_be_read
it "shuts the gate outside a bb thread" shuts_the_gate_outside_a_bb_thread
it "shuts the gate when no provider is configured" shuts_the_gate_when_no_provider_is_configured
it "harvests a ticket it has not seen" harvests_a_ticket_it_has_not_seen
it "skips a ticket already harvested at that resolution" skips_a_ticket_already_harvested_at_that_resolution
it "harvests again after a later resolution" harvests_again_after_a_later_resolution
it "compares resolution times across offsets" compares_resolution_times_across_offsets
it "reads the key from a ticket URL" reads_the_key_from_a_ticket_url
it "records a ticket that yielded nothing in the run-wide file only" records_a_ticket_that_yielded_nothing_in_the_run_wide_file_only
it "records each touched repo and keeps the rest of its state" records_each_touched_repo_and_keeps_the_rest_of_its_state
it "writes nothing for a repo without a knowledge base" writes_nothing_for_a_repo_without_a_knowledge_base
it "keeps every ticket when threads record at once" keeps_every_ticket_when_threads_record_at_once
it "never overwrites a state file it cannot read" never_overwrites_a_state_file_it_cannot_read
it "refuses a ticket or time it cannot read" refuses_a_ticket_or_time_it_cannot_read

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
