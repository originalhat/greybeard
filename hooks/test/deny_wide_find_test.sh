#!/usr/bin/env bash
# Behavior tests for deny-wide-find.sh. Run: bash hooks/test/deny_wide_find_test.sh
set -uo pipefail

HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../deny-wide-find.sh"
passed=0
failed=0

decision() {
  jq -n --arg c "$1" '{tool_input: {command: $c}}' | bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecision // empty'
}

expect() {
  local want="$1" cmd="$2" got
  got="$(decision "$cmd")"
  if [ "$got" = "$want" ]; then passed=$((passed + 1)); echo "ok   [${want:-allow}] $cmd"
  else failed=$((failed + 1)); echo "FAIL [${want:-allow}] $cmd (got [${got:-allow}])"; fi
}

expect deny 'find / -name "actioncable-8*"'
expect deny 'find ~ -name foo.rb'
expect deny 'find ~/ -type d -name gems'
expect deny 'find $HOME -name x'
expect deny 'find /Users/someone -name x 2>/dev/null'
expect deny 'cd /tmp && find / -name x'
expect deny 'sudo find / -name x'
expect deny 'echo $(find / -name x | head -1)'
expect "" 'find . -name x'
expect "" 'find /tmp/work -name x'
expect "" 'find ~/workspace/app -name x'
expect "" 'docker exec app find / -name x'
expect "" 'docker compose exec web find / -name x'
expect "" 'git log --oneline'

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
