#!/usr/bin/env bash
# Lists the Claude Code memory notes an implementation track left behind, so tidy can sort them.
#
# Usage: track-memory.sh --checkout <main checkout path> [--ticket <ID>] [--branch <name>] [--since <YYYY-MM-DDTHH:MM:SS>]
#   At least one of --ticket, --branch, --since.
#   Searches the checkout's memory folder plus those of its subfolders and sibling worktrees
#   (same encoded prefix) under ${CLAUDE_CONFIG_DIR:-~/.claude}/projects.
#
# One line per note: <absolute path><TAB><reasons>, reasons from ticket, branch, changed.
# Prints nothing when there is no memory or no match. Exit 2 on bad arguments.
set -euo pipefail

checkout=""
ticket=""
branch=""
since=""
while [ $# -gt 0 ]; do
  case "$1" in
    --checkout) checkout="${2:?--checkout needs a path}"; shift 2 ;;
    --ticket) ticket="${2:?--ticket needs an ID}"; shift 2 ;;
    --branch) branch="${2:?--branch needs a name}"; shift 2 ;;
    --since) since="${2:?--since needs a time}"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -n "$checkout" ] || { echo "--checkout is required" >&2; exit 2; }
[ -n "$ticket$branch$since" ] || { echo "give at least one of --ticket, --branch, --since" >&2; exit 2; }

projects="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
encoded="$(printf '%s' "${checkout%/}" | sed 's/[^A-Za-z0-9]/-/g')"

ticket_pattern=""
if [ -n "$ticket" ]; then
  prefix="$(printf '%s' "$ticket" | sed -E 's/[-_ ]?[0-9]+$//')"
  number="$(printf '%s' "$ticket" | grep -oE '[0-9]+$' || true)"
  if [ -n "$prefix" ] && [ -n "$number" ]; then
    ticket_pattern="(^|[^A-Za-z0-9])${prefix}[-_ ]?${number}([^0-9]|$)"
  else
    ticket_pattern="$ticket"
  fi
fi

since_ref=""
if [ -n "$since" ]; then
  since_ref="$(mktemp "${TMPDIR:-/tmp}/track-memory.XXXXXX")"
  trap 'rm -f "$since_ref"' EXIT
  stamp="$(printf '%s' "$since" | sed -E 's/[-:T]//g; s/^([0-9]{12})([0-9]{2}).*/\1.\2/')"
  touch -t "$stamp" "$since_ref"
fi

for dir in "$projects/$encoded/memory" "$projects/$encoded"-*/memory; do
  [ -d "$dir" ] || continue
  for file in "$dir"/*.md; do
    [ -f "$file" ] || continue
    [ "$(basename "$file")" = "MEMORY.md" ] && continue
    reasons=""
    if [ -n "$ticket_pattern" ] && { basename "$file" | grep -qiE -- "$ticket_pattern" || grep -qiE -- "$ticket_pattern" "$file"; }; then
      reasons="ticket"
    fi
    if [ -n "$branch" ] && grep -qF -- "$branch" "$file"; then
      reasons="${reasons:+$reasons,}branch"
    fi
    if [ -n "$since_ref" ] && [ "$file" -nt "$since_ref" ]; then
      reasons="${reasons:+$reasons,}changed"
    fi
    [ -n "$reasons" ] && printf '%s\t%s\n' "$file" "$reasons"
  done
done | sort
