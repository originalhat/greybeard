#!/usr/bin/env bash
# The one way a run talks to its broker (BROKER.md): a child thread on the provider approved for PHI that does the lookups that may hold it.
# That provider and model come from $GREYBEARD_DATA/overlays/broker.env (BROKER_PROVIDER=, BROKER_MODEL=).
# Usage: broker.sh start [--title T] [--budget N] | ask <broker-id> <request-file> [--timeout 15m] | stop <broker-id>
# A reply is printed only after it passes phi-lint. Nothing else the broker wrote is ever printed.
# Exit: 0 ok, 2 usage, 3 broker unavailable, 4 refused by phi-lint, 5 timed out, 6 over budget.
set -uo pipefail
umask 077

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DATA="${GREYBEARD_DATA:-$HOME/.greybeard-data}"
LINT="${PHI_LINT:-$ROOT/scripts/phi-lint.py}"
STATE="${TMPDIR:-/tmp}/greybeard-broker"
POLL="${BROKER_POLL_SECONDS:-5}"
BUDGET=20

die() { local code="$1"; shift; echo "$*"; exit "$code"; }
usage() { die 2 "usage: broker.sh start [--title T] [--budget N] | ask <broker-id> <request-file> [--timeout 15m] | stop <broker-id>"; }

seconds() {
  case "$1" in
    *[!0-9smh]* | "" | [smh]*) return 1 ;;
    *h) echo $((${1%h} * 3600)) ;;
    *m) echo $((${1%m} * 60)) ;;
    *) echo "${1%s}" ;;
  esac
}

# Reads bb's JSON on stdin. Prints only what the expression picks, never the rest.
pick() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)" 2>/dev/null; }

events_after() { bb thread log "$1" --format json --after-seq "$2" --all 2>/dev/null; }

last_seq() { events_after "$1" 0 | pick 'max([e["seq"] for e in d], default=0)'; }

# "<status> <seq>" of the newest turn that took input or started after the mark and has finished.
finished_turn() {
  events_after "$1" "$2" | python3 -c '
import json, sys
mark, ours, done = int(sys.argv[1]), set(), ""
for event in json.load(sys.stdin):
    if event["seq"] <= mark:
        continue
    turn = event.get("scope", {}).get("turnId")
    if event["type"] in ("turn/started", "turn/input/accepted"):
        ours.add(turn)
    elif event["type"] == "turn/completed" and turn in ours:
        done = "%s %d" % (event["data"].get("status", "unknown"), event["seq"])
print(done)
' "$2" 2>/dev/null
}

# Waits for a turn newer than the mark whose output satisfies $3, and leaves that output in $4.
# A thread can still look idle, with the last turn's output, before the new turn starts, so only the log counts.
await_reply() {
  local id="$1" mark="$2" wanted="$3" into="$4" deadline="$5"
  local turn status state errors=0
  while :; do
    turn="$(finished_turn "$id" "$mark")"
    if [ -n "$turn" ]; then
      status="${turn% *}"
      mark="${turn#* }"
      [ "$status" = completed ] || { reason="its turn ended $status"; return 3; }
      bb thread output "$id" --json 2>/dev/null | pick 'd["output"] or ""' > "$into"
      grep -qE "$wanted" "$into" && return 0
    fi
    state="$(bb thread show "$id" --json 2>/dev/null | pick '"%s %d" % (d["thread"]["status"], d["thread"].get("queuedMessageCount") or 0)')"
    if [ -n "$turn" ] && [ "$state" = "idle 0" ]; then
      reason="it did not answer as asked"; return 3
    fi
    case "$state" in
      error*) errors=$((errors + 1)) ;;
      *) errors=0 ;;
    esac
    [ "$errors" -lt 3 ] || { reason="its thread errored"; return 3; }
    [ "$(date +%s)" -lt "$deadline" ] || { reason="no reply in time"; return 5; }
    sleep "$POLL"
  done
}

overlay_value() {
  sed -nE "s/^$1=([^[:space:]#]+).*$/\\1/p" "$DATA/overlays/broker.env" 2>/dev/null | tail -1
}

start() {
  local title="broker: knowledge lookups" budget="$BUDGET"
  while [ $# -gt 0 ]; do
    case "$1" in
      --title) [ $# -ge 2 ] || usage; title="$2"; shift 2 ;;
      --budget) [ $# -ge 2 ] && [[ "$2" =~ ^[1-9][0-9]*$ ]] || usage; budget="$2"; shift 2 ;;
      *) usage ;;
    esac
  done
  [ -n "${BB_PROJECT_ID:-}" ] && [ -n "${BB_THREAD_ID:-}" ] && [ -n "${BB_ENVIRONMENT_ID:-}" ] ||
    die 3 "broker unavailable: not running in a bb thread"

  cat > "$work/prompt.md" <<PROMPT
You are the broker for this run. Read $ROOT/workflows/knowledge-extraction/BROKER.md and follow it.

- Greybeard root: $ROOT
- Data directory: $DATA
- Concrete tools for each source (private): $DATA/overlays/knowledge-sources.md

This first turn takes no request. Read the brief and the overlay, then answer exactly READY.
PROMPT

  local spawned id limit status provider model
  provider="$(overlay_value BROKER_PROVIDER)"
  model="$(overlay_value BROKER_MODEL)"
  [ -n "$provider" ] || die 3 "broker unavailable: no provider approved for PHI is configured in $DATA/overlays/broker.env"
  spawned="$(bb thread spawn --project "$BB_PROJECT_ID" \
    --parent-thread "$BB_THREAD_ID" --lifecycle-owner-thread "$BB_THREAD_ID" \
    --parent-notifications off --environment "$BB_ENVIRONMENT_ID" \
    --provider "$provider" ${model:+--model "$model"} --permission-mode full \
    --title "$title" --prompt-file "$work/prompt.md" --json 2>/dev/null)"
  id="$(pick 'd["id"]' <<< "$spawned")"
  [ -n "$id" ] || die 3 "broker unavailable: $(pick '" ".join(d["error"]["message"].split())' <<< "$spawned" || echo "spawn failed")"

  limit="$(seconds "${BROKER_START_TIMEOUT:-5m}")" || usage
  await_reply "$id" 0 '^[[:space:]]*READY[[:space:]]*$' "$work/reply" $(($(date +%s) + limit))
  status=$?
  if [ "$status" -ne 0 ] || [ "$(tr -d '[:space:]' < "$work/reply")" != READY ]; then
    bb thread stop "$id" >/dev/null 2>&1
    die 3 "broker unavailable: $id did not answer READY (${reason:-it said something else})"
  fi
  mkdir -p "$STATE"
  echo "$budget" > "$STATE/$id.budget"
  echo "$id"
}

take_turn() {
  local lock="$1" deadline="$2" until
  while ! mkdir "$lock" 2>/dev/null; do
    until="$(cat "$lock/until" 2>/dev/null)"
    if [ -n "$until" ] && [ "$until" -lt "$(date +%s)" ]; then
      rm -rf "$lock"
      continue
    fi
    [ "$(date +%s)" -lt "$deadline" ] || return 1
    sleep "$POLL"
  done
  held="$lock"
  echo "$deadline" > "$lock/until"
}

lint_refusal() {
  local patterns="$DATA/overlays/phi-patterns.txt" run=("$LINT") output status
  case "$LINT" in *.py) run=(python3 "$LINT") ;; esac
  [ -f "$patterns" ] && run+=(--patterns "$patterns")
  output="$("${run[@]}" "$1" 2>/dev/null)"
  status=$?
  [ "$status" -eq 0 ] && return 1
  if [ "$status" -eq 1 ]; then
    sed -nE 's/^.*:[0-9]+: ([A-Za-z0-9_-]+)$/\1/p' <<< "$output" | sort -u | paste -sd, - | sed 's/,/, /g'
  else
    echo "lint did not run (exit $status)"
  fi
}

ask() {
  [ $# -ge 2 ] || usage
  local id="$1" file="$2" timeout=15m limit request asked budget deadline mark status rules
  shift 2
  while [ $# -gt 0 ]; do
    case "$1" in
      --timeout) [ $# -ge 2 ] || usage; timeout="$2"; shift 2 ;;
      *) usage ;;
    esac
  done
  limit="$(seconds "$timeout")" || usage
  request="$(sed -nE 's/^request:[[:space:]]*([A-Za-z0-9_-]+)[[:space:]]*$/\1/p' "$file" 2>/dev/null | head -1)"
  [ -n "$request" ] || die 2 "broker: $file has no 'request: <id>' line"

  mkdir -p "$STATE"
  deadline=$(($(date +%s) + limit))
  take_turn "$STATE/$id.lock" "$deadline" || die 5 "$request timed out waiting for the request ahead of it"

  asked="$(cat "$STATE/$id.asks" 2>/dev/null || echo 0)"
  budget="$(cat "$STATE/$id.budget" 2>/dev/null || echo "$BUDGET")"
  [ "$asked" -lt "$budget" ] || die 6 "$request not sent: broker $id has had its $budget requests"

  mark="$(last_seq "$id")"
  [ -n "$mark" ] || die 3 "$request not sent: broker $id is unavailable"
  bb thread tell "$id" --message-file "$file" --mode queue --json >/dev/null 2>&1 ||
    die 3 "$request not sent: broker $id is unavailable"
  echo $((asked + 1)) > "$STATE/$id.asks"

  await_reply "$id" "$mark" "^[[:space:]]*request:[[:space:]]*${request}[[:space:]]*$" "$work/reply" "$deadline"
  status=$?
  [ "$status" -ne 5 ] || die 5 "$request timed out after $timeout"
  [ "$status" -eq 0 ] || die "$status" "$request failed: broker $id: $reason"

  if rules="$(lint_refusal "$work/reply")"; then
    die 4 "$request refused by phi-lint: $rules"
  fi
  cat "$work/reply"
}

stop() {
  [ $# -eq 1 ] || usage
  bb thread tell "$1" "The run is over. Take no more requests and answer DONE." --mode queue --json >/dev/null 2>&1 ||
    die 3 "broker $1 could not be told the run is over"
  echo "broker $1 told the run is over"
}

[ $# -ge 1 ] || usage
command="$1"; shift
held="" reason=""
work="$(mktemp -d "${TMPDIR:-/tmp}/broker.XXXXXX")" || exit 1
trap 'rm -rf "$work" ${held:+"$held"}' EXIT
case "$command" in
  start | ask | stop) "$command" "$@" ;;
  *) usage ;;
esac
