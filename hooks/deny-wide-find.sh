#!/usr/bin/env bash
# PreToolUse hook for Bash. Refuses a find that starts at / or the home directory: it scans the whole
# disk, outlives the 2-minute command limit, and usually hunts for a library that lives in an app container.
COMMAND=$(jq -r '.tool_input.command // empty')
[ -z "$COMMAND" ] && exit 0
RE='(^|[;&|(]|\$\()[[:space:]]*(sudo[[:space:]]+)?find[[:space:]]+(/|~/?|\$HOME/?|/Users/[^/[:space:]]+/?)([[:space:]]|$)'
printf '%s\n' "$COMMAND" | grep -qE "$RE" || exit 0
reason='find from / or ~ scans the whole disk and outlives the 2-minute limit. A Ruby gem used by an app that runs in Docker is in its container: docker compose exec <service> bundle show <gem> (or bundle exec gem contents <gem>). A JS package is under the repo node_modules or its Yarn cache. Otherwise search a specific directory.'
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
