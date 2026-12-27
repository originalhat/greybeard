#!/usr/bin/env bash
# Compares HEAD to the newest SHA any code-review run record holds for a branch.
#
# Usage: last-reviewed-sha.sh <repo> <branch> [head-sha]
#   Run from inside the target repo checkout when head-sha is omitted.
#   For a stacked branch, REVIEW_BASE=origin/<parent>; when unset, the newest record's **Base:** line, else origin/main.
#
# Exit 0: HEAD is the last reviewed SHA, or has the same branch diff (a clean rebase),
#         or adds and removes the same lines from the record's **Base:** (a replay onto a rewritten parent).
# Exit 1: HEAD is not the last reviewed SHA. Run `review --fix` before pushing.
# Exit 2: no record for this branch in runs/ or fix-runs/.
set -euo pipefail

repo="${1:?repo}"
branch="${2:?branch}"
head="${3:-$(git rev-parse HEAD)}"
data="${GREYBEARD_DATA:-$HOME/.greybeard-data}/output/code-review/$repo"
slug="$(printf '%s' "$branch" | tr '/' '-')"

SHA_LINE_RE='^[-*[:space:]]*(\*\*)?(HEAD SHA|Final SHA):(\*\*)?[[:space:]`]*[0-9a-f]{7,40}'
record_sha() {
  grep -h -o -E "$SHA_LINE_RE" "$1" | tail -1 | grep -o -E '[0-9a-f]{7,40}$' || true
}
# The base a stacked branch was reviewed against, from the record's **Base:** line.
record_base_ref() {
  grep -h -o -E '^\*\*Base:\*\* *[^ @(]+ *@' "$1" | tail -1 | sed -E 's/^\*\*Base:\*\* *//; s/ *@$//' || true
}

# A record that reviewed HEAD itself counts whatever branch it was filed under;
# renaming the branch after the review must not make HEAD look unreviewed.
for f in "$data"/runs/*.md "$data"/fix-runs/*.md; do
  [ -f "$f" ] || continue
  sha="$(record_sha "$f")"
  [ -n "$sha" ] || continue
  case "$head" in "$sha"*) echo "match (HEAD $head reviewed in $(basename "$f"))"; exit 0 ;; esac
  case "$sha" in "$head"*) echo "match (HEAD $head reviewed in $(basename "$f"))"; exit 0 ;; esac
done

newest=""
newest_sha=""
for f in "$data"/runs/*.md "$data"/fix-runs/*.md; do
  [ -f "$f" ] || continue
  case "$(basename "$f")" in
    *"$slug"*) ;;
    *) grep -q -F -- "$branch" "$f" || continue ;;
  esac
  sha="$(record_sha "$f")"
  [ -n "$sha" ] || continue
  if [ -z "$newest" ] || [ "$f" -nt "$newest" ] || { ! [ "$newest" -nt "$f" ] && [[ "$f" > "$newest" ]]; }; then
    newest="$f"
    newest_sha="$sha"
  fi
done

if [ -z "$newest_sha" ]; then
  echo "no reviewed SHA recorded for $repo $branch under $data"
  exit 2
fi

if [ -z "${REVIEW_BASE:-}" ]; then
  ref="$(record_base_ref "$newest")"
  for cand in "$ref" "origin/$ref"; do
    if [ -n "$ref" ] && git rev-parse --verify -q "$cand^{commit}" >/dev/null; then REVIEW_BASE="$cand"; break; fi
  done
fi
echo "base:          ${REVIEW_BASE:-origin/main}"

echo "last reviewed: $newest_sha ($(basename "$newest"))"
echo "head:          $head"
case "$head" in "$newest_sha"*) echo "match"; exit 0 ;; esac
case "$newest_sha" in "$head"*) echo "match"; exit 0 ;; esac

branch_patch_id() {
  local base
  base="$(git merge-base "${REVIEW_BASE:-origin/main}" "$1" 2>/dev/null)" || return 1
  git diff "$base" "$1" | git patch-id --stable | awk '{print $1}'
}
# The lines a branch adds and removes, per file, ignoring context lines and line numbers.
change_id() {
  git diff --no-color -U0 "$1" "$2" | grep -E '^(diff --git|[+-])' | grep -vE '^(\+\+\+|---) ' | git hash-object --stdin
}
record_base() {
  grep -h -o -E '^\*\*Base:\*\* .*@ *[0-9a-f]{7,40}' "$1" | tail -1 | grep -o -E '[0-9a-f]{7,40}$' || true
}
if git cat-file -e "$newest_sha^{commit}" 2>/dev/null; then
  reviewed_pid="$(branch_patch_id "$newest_sha" || true)"
  head_pid="$(branch_patch_id "$head" || true)"
  if [ -n "$reviewed_pid" ] && [ "$reviewed_pid" = "$head_pid" ]; then
    echo "match (same branch diff as the reviewed SHA; rebased or amended message only)"
    exit 0
  fi
  # A stacked branch replayed onto a rewritten parent: compare its own changes from the base the review recorded.
  reviewed_base="$(record_base "$newest")"
  head_base="$(git merge-base "${REVIEW_BASE:-origin/main}" "$head" 2>/dev/null || true)"
  if [ -n "$reviewed_base" ] && [ -n "$head_base" ] \
    && git merge-base --is-ancestor "$reviewed_base" "$newest_sha" 2>/dev/null \
    && [ "$(change_id "$reviewed_base" "$newest_sha")" = "$(change_id "$head_base" "$head")" ]; then
    echo "match (same added and removed lines as the reviewed SHA, from its recorded base; replayed onto a rewritten parent)"
    exit 0
  fi
fi
echo "HEAD is not the last reviewed SHA; run review --fix before pushing"
exit 1
