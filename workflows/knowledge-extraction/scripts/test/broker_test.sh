#!/usr/bin/env bash
# Behavior tests for broker.sh. Run: bash workflows/knowledge-extraction/scripts/test/broker_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../broker.sh"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/broker-test.XXXXXX")" || exit 1
  export TMPDIR="$WORK/tmp" FAKE="$WORK/fake" GREYBEARD_DATA="$WORK/data"
  export BB_PROJECT_ID=proj_1 BB_THREAD_ID=thr_run BB_ENVIRONMENT_ID=env_1
  export BROKER_POLL_SECONDS=0.05 BROKER_START_TIMEOUT=3s PHI_LINT="$WORK/bin/phi-lint"
  export PATH="$WORK/bin:$PATH"
  mkdir -p "$TMPDIR" "$FAKE" "$WORK/bin" "$GREYBEARD_DATA/overlays"
  fake_bb > "$WORK/bin/bb"
  printf 'BROKER_PROVIDER=phi-provider\nBROKER_MODEL=mid-model\n' > "$GREYBEARD_DATA/overlays/broker.env"
  cat > "$PHI_LINT" <<'LINT'
#!/usr/bin/env bash
file="${!#}"
hits="$(grep -n 'jane@' "$file" | cut -d: -f1)"
[ -z "$hits" ] && exit 0
for line in $hits; do echo "$file:$line: email-address"; done
exit 1
LINT
  chmod +x "$WORK/bin/bb" "$PHI_LINT"
  printf 'request: R-3\nquestion: Q-CLMS-001\nneed: is it ever missing?\nsources: production app\n' > "$WORK/request"
}

fake_bb() {
  cat <<'PY'
#!/usr/bin/env python3
import json, os, sys

FAKE = os.environ["FAKE"]
STATE = os.path.join(FAKE, "state.json")
args = sys.argv[1:]
command = args[1]

def setting(name, default=None):
    path = os.path.join(FAKE, name)
    return open(path).read() if os.path.exists(path) else default

def option(name):
    return args[args.index(name) + 1]

state = json.load(open(STATE)) if os.path.exists(STATE) else {"events": [], "turns": [], "output": "", "count": 0}

def save():
    json.dump(state, open(STATE, "w"))

def event(kind, turn, **data):
    state["events"].append({"seq": len(state["events"]) + 1, "type": kind,
                            "scope": {"kind": "turn", "turnId": turn}, "data": data})

def queue_turn(reply):
    state["count"] += 1
    state["turns"].append({"id": f"t{state['count']}", "reply": reply, "started": False,
                           "wait": int(setting("start_delay", "0"))})

def tick():
    if not state["turns"] or setting("never_completes") is not None:
        return
    turn = state["turns"][0]
    if turn["wait"] > 0:
        turn["wait"] -= 1
        return
    if setting("thread_status") == "error":
        return
    if not turn["started"]:
        turn["started"] = True
        event("turn/started", turn["id"])
        event("turn/input/accepted", turn["id"])
        return
    state["turns"].pop(0)
    state["output"] = turn["reply"]
    event("item/completed", turn["id"], item={"text": turn["reply"]})
    event("turn/completed", turn["id"], status=setting("turn_status", "completed"))

with open(os.path.join(FAKE, "calls"), "a") as calls:
    calls.write(" ".join(args) + "\n")

if command == "spawn":
    if setting("spawn_fails") is not None:
        print(json.dumps({"ok": False, "error": {"code": "error", "message": "provider not available"}}))
        sys.exit(1)
    open(os.path.join(FAKE, "prompt"), "w").write(open(option("--prompt-file")).read())
    queue_turn(setting("ready_reply", "READY\n"))
    save()
    print(json.dumps({"id": "thr_broker"}))
elif command == "tell":
    message = open(option("--message-file")).read() if "--message-file" in args else args[3]
    with open(os.path.join(FAKE, "told"), "a") as told:
        told.write(message + "\n")
    if setting("earlier_reply") is not None:
        queue_turn(setting("earlier_reply"))
    queue_turn(setting("reply", ""))
    save()
    print(json.dumps({"threadId": args[2]}))
elif command == "log":
    tick()
    save()
    after = int(option("--after-seq")) if "--after-seq" in args else 0
    print(json.dumps([e for e in state["events"] if e["seq"] > after]))
elif command == "show":
    running = bool(state["turns"]) and state["turns"][0]["started"]
    queued = sum(1 for t in state["turns"] if not t["started"])
    status = setting("thread_status") or ("active" if running else "idle")
    print(json.dumps({"thread": {"status": status, "queuedMessageCount": queued}}))
elif command == "output":
    print(json.dumps({"output": state["output"]}))
elif command == "stop":
    print(json.dumps({"ok": True}))
PY
}

reply() { printf '%b' "$1" > "$FAKE/${2:-reply}"; }
good_reply() { reply 'request: R-3\nstatus: done\nfacts:\n  - the payee is never missing  (source: production app, 2026-12-31)\n'; }

broker() { bash "$SCRIPT" "$@" > "$WORK/out" 2>&1; status=$?; echo "exit $status" >> "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { grep -qF -- "$1" "$WORK/out" && fail "expected output not to contain [$1]"; true; }
assert_exit() { grep -qx "exit $1" "$WORK/out" || fail "expected exit $1"; }
assert_lines() { [ "$(grep -vc '^exit ' "$WORK/out")" = "$1" ] || fail "expected $1 line(s) of output"; }
assert_call() { grep -qF -- "$1" "$FAKE/calls" || fail "expected a bb call containing [$1]"; }
assert_nothing_told() { [ ! -e "$FAKE/told" ] || fail "expected nothing to be sent to the broker"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
  rm -rf "${WORK:-/nonexistent}"
}

starts_a_child_on_the_phi_approved_provider_and_prints_its_id() {
  broker start
  assert_exit 0
  [ "$(head -1 "$WORK/out")" = thr_broker ] || fail "expected the broker id first"
  assert_lines 1
  assert_call "--provider phi-provider --model mid-model --permission-mode full"
  assert_call "--parent-thread thr_run --lifecycle-owner-thread thr_run"
  assert_call "--project proj_1"
  assert_call "--environment env_1"
}

never_lets_the_broker_wake_the_run_with_an_unlinted_reply() {
  broker start
  assert_call "--parent-notifications off"
}

briefs_the_broker_from_the_public_brief_and_the_private_overlay() {
  broker start
  grep -q 'workflows/knowledge-extraction/BROKER.md' "$FAKE/prompt" || fail "prompt does not name the brief"
  grep -qF "$GREYBEARD_DATA/overlays/knowledge-sources.md" "$FAKE/prompt" || fail "prompt does not name the overlay"
}

refuses_to_start_without_a_phi_approved_provider() {
  rm "$GREYBEARD_DATA/overlays/broker.env"
  broker start
  assert_exit 3
  assert_lines 1
  assert_out_contains "no provider approved for PHI"
  [ ! -e "$FAKE/calls" ] || ! grep -q "thread spawn" "$FAKE/calls" || fail "spawned without a provider"
}

reports_bedrock_unavailable_in_one_line() {
  touch "$FAKE/spawn_fails"
  broker start
  assert_exit 3
  assert_lines 1
  assert_out_contains "provider not available"
}

gives_up_when_the_broker_does_not_say_ready() {
  reply 'Please run aws sso login\n' ready_reply
  broker start
  assert_exit 3
  assert_lines 1
  assert_out_contains "READY"
  assert_out_lacks "sso login"
}

gives_up_when_the_first_turn_fails() {
  echo -n failed > "$FAKE/turn_status"
  broker start
  assert_exit 3
}

gives_up_when_the_broker_thread_errors() {
  echo -n error > "$FAKE/thread_status"
  broker start
  assert_exit 3
}

gives_up_when_the_broker_never_answers() {
  touch "$FAKE/never_completes"
  BROKER_START_TIMEOUT=1s broker start
  assert_exit 3
}

prints_a_clean_reply() {
  good_reply
  broker ask thr_broker "$WORK/request"
  assert_exit 0
  assert_out_contains "the payee is never missing"
  grep -qF 'need: is it ever missing?' "$FAKE/told" || fail "request not sent"
}

withholds_a_reply_that_fails_the_lint() {
  reply 'request: R-3\nstatus: done\nfacts:\n  - jane@example.com has no payee\n'
  broker ask thr_broker "$WORK/request"
  assert_exit 4
  assert_out_contains "R-3 refused by phi-lint: email-address"
  assert_lines 1
  assert_out_lacks "jane"
  assert_out_lacks "payee"
}

withholds_the_reply_when_the_lint_cannot_run() {
  good_reply
  PHI_LINT="$WORK/bin/missing" broker ask thr_broker "$WORK/request"
  assert_exit 4
  assert_out_lacks "payee"
}

lints_with_the_private_patterns_when_there_are_some() {
  good_reply
  touch "$GREYBEARD_DATA/overlays/phi-patterns.txt"
  printf '#!/usr/bin/env bash\necho "$@" > "$FAKE/lint_args"\n' > "$PHI_LINT"
  broker ask thr_broker "$WORK/request"
  grep -qF -- "--patterns $GREYBEARD_DATA/overlays/phi-patterns.txt" "$FAKE/lint_args" || fail "patterns not passed"
}

gives_up_on_a_reply_that_takes_too_long() {
  touch "$FAKE/never_completes"
  broker ask thr_broker "$WORK/request" --timeout 1s
  assert_exit 5
  assert_out_contains "R-3 timed out"
}

stops_asking_after_twenty_requests() {
  good_reply
  for _ in $(seq 20); do broker ask thr_broker "$WORK/request"; done
  assert_exit 0
  rm "$FAKE/told"
  broker ask thr_broker "$WORK/request"
  assert_exit 6
  assert_nothing_told
}

takes_as_many_requests_as_the_run_asked_for_at_start() {
  broker start --budget 21
  assert_exit 0
  good_reply
  for _ in $(seq 21); do broker ask thr_broker "$WORK/request"; done
  assert_exit 0
  broker ask thr_broker "$WORK/request"
  assert_exit 6
  assert_out_contains "21 requests"
}

refuses_a_budget_that_is_not_a_number() {
  broker start --budget lots
  assert_exit 2
}

waits_for_the_new_turn_when_the_broker_still_looks_idle() {
  reply 'request: R-2\nstatus: done\nfacts:\n  - the previous answer\n' ready_reply
  broker start
  echo -n 4 > "$FAKE/start_delay"
  good_reply
  broker ask thr_broker "$WORK/request"
  assert_exit 0
  assert_out_contains "the payee is never missing"
  assert_out_lacks "the previous answer"
}

waits_past_an_earlier_turn_for_its_own_reply() {
  reply 'request: R-2\nstatus: done\nfacts:\n  - the late answer\n' earlier_reply
  good_reply
  broker ask thr_broker "$WORK/request"
  assert_exit 0
  assert_out_contains "the payee is never missing"
  assert_out_lacks "the late answer"
}

withholds_a_reply_to_some_other_request() {
  reply 'request: R-9\nstatus: done\nfacts:\n  - something else\n'
  broker ask thr_broker "$WORK/request" --timeout 3s
  assert_exit 3
  assert_out_lacks "something else"
}

reports_a_broker_that_dies_mid_run() {
  good_reply
  echo -n error > "$FAKE/thread_status"
  broker ask thr_broker "$WORK/request"
  assert_exit 3
  assert_out_lacks "payee"
}

sends_one_request_at_a_time() {
  good_reply
  mkdir -p "$TMPDIR/greybeard-broker/thr_broker.lock"
  echo $(($(date +%s) + 600)) > "$TMPDIR/greybeard-broker/thr_broker.lock/until"
  broker ask thr_broker "$WORK/request" --timeout 1s
  assert_exit 5
  assert_nothing_told
}

takes_over_from_an_ask_that_died() {
  good_reply
  mkdir -p "$TMPDIR/greybeard-broker/thr_broker.lock"
  echo $(($(date +%s) - 1)) > "$TMPDIR/greybeard-broker/thr_broker.lock/until"
  broker ask thr_broker "$WORK/request"
  assert_exit 0
}

refuses_a_request_without_an_id() {
  echo 'need: something' > "$WORK/request"
  broker ask thr_broker "$WORK/request"
  assert_exit 2
  assert_nothing_told
}

tells_the_broker_the_run_is_over_without_archiving_it() {
  broker stop thr_broker
  assert_exit 0
  grep -qi 'run is over' "$FAKE/told" || fail "broker not told"
  grep -q 'archive' "$FAKE/calls" && fail "expected no archive"
  true
}

it "starts a child on the PHI-approved provider and prints its id" starts_a_child_on_the_phi_approved_provider_and_prints_its_id
it "refuses to start without a PHI-approved provider" refuses_to_start_without_a_phi_approved_provider
it "never lets the broker wake the run with an unlinted reply" never_lets_the_broker_wake_the_run_with_an_unlinted_reply
it "briefs the broker from the public brief and the private overlay" briefs_the_broker_from_the_public_brief_and_the_private_overlay
it "reports Bedrock unavailable in one line" reports_bedrock_unavailable_in_one_line
it "gives up when the broker does not say READY" gives_up_when_the_broker_does_not_say_ready
it "gives up when the first turn fails" gives_up_when_the_first_turn_fails
it "gives up when the broker thread errors" gives_up_when_the_broker_thread_errors
it "gives up when the broker never answers" gives_up_when_the_broker_never_answers
it "prints a clean reply" prints_a_clean_reply
it "withholds a reply that fails the lint" withholds_a_reply_that_fails_the_lint
it "withholds the reply when the lint cannot run" withholds_the_reply_when_the_lint_cannot_run
it "lints with the private patterns when there are some" lints_with_the_private_patterns_when_there_are_some
it "gives up on a reply that takes too long" gives_up_on_a_reply_that_takes_too_long
it "stops asking after twenty requests" stops_asking_after_twenty_requests
it "takes as many requests as the run asked for at start" takes_as_many_requests_as_the_run_asked_for_at_start
it "refuses a budget that is not a number" refuses_a_budget_that_is_not_a_number
it "waits for the new turn when the broker still looks idle" waits_for_the_new_turn_when_the_broker_still_looks_idle
it "waits past an earlier turn for its own reply" waits_past_an_earlier_turn_for_its_own_reply
it "withholds a reply to some other request" withholds_a_reply_to_some_other_request
it "reports a broker that dies mid-run" reports_a_broker_that_dies_mid_run
it "sends one request at a time" sends_one_request_at_a_time
it "takes over from an ask that died" takes_over_from_an_ask_that_died
it "refuses a request without an id" refuses_a_request_without_an_id
it "tells the broker the run is over without archiving it" tells_the_broker_the_run_is_over_without_archiving_it

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
