#!/usr/bin/env bash
# Runs a DevBrowser script file in a bb browser-automation session; prints its return value and image paths.
# Usage: browser-run.sh <session-id> <script.js> [timeout]   (write the script with the Write tool)
set -euo pipefail
id="${1:?session id}"; file="${2:?script file}"; timeout="${3:-60s}"
host="$(bb status --json | jq -r '.thread.environment.hostId')"
path="$(cd "$(dirname "$file")" && pwd)/$(basename "$file")"
out="$(bb browser-automation run "$id" --script-file "$path" --script-host "$host" --timeout "$timeout" --json)"
printf '%s' "$out" | jq -r '.text // empty' | { jq . 2>/dev/null || cat; }
printf '%s' "$out" | jq -r '.images[]?.path // empty' | sed 's/^/image: /'
exit "$(printf '%s' "$out" | jq -r '.exitCode // 0')"
