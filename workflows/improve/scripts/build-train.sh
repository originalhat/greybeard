#!/usr/bin/env bash
# Merges each --hero round's branch onto origin/main into one throwaway train branch.
#
# Usage: build-train.sh <train-branch> <round-branch>...
#   Run from inside a clean checkout. Creates <train-branch> from origin/main and switches to it.
#   A round that conflicts is left out and the next one is tried.
#
# One `merged: <branch>`, `dropped: <branch> (conflicts: <files>)` or
# `dropped: <branch> (merge failed: <error>)` line per round, then
# `train: <sha>`. Exit 0 when at least one round merged, 1 when none did, 2 on bad input.
set -euo pipefail

train="${1:?usage: build-train.sh <train-branch> <round-branch>...}"
shift
[ $# -gt 0 ] || { echo "usage: build-train.sh <train-branch> <round-branch>..." >&2; exit 2; }

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "checkout has uncommitted changes; commit or move them first" >&2
  exit 2
fi
if git show-ref --verify --quiet "refs/heads/$train"; then
  echo "$train already exists; pick a new train name" >&2
  exit 2
fi

git switch -q --no-track -c "$train" origin/main

merging() { git rev-parse -q --verify MERGE_HEAD > /dev/null; }

try_merge() {
  git merge -q --no-ff --no-edit -m "Train: merge $1" "$1" > /dev/null 2> "$err_file"
}

err_file="$(mktemp "${TMPDIR:-/tmp}/build-train.XXXXXX")"
trap 'rm -f "$err_file"' EXIT

merged=0
for branch in "$@"; do
  if try_merge "$branch" || { ! merging && try_merge "$branch"; }; then
    echo "merged: $branch"
    merged=$((merged + 1))
  elif merging; then
    conflicts="$(git diff --name-only --diff-filter=U | paste -sd, - | sed 's/,/, /g')"
    git merge --abort
    echo "dropped: $branch (conflicts: ${conflicts:-unknown})"
  else
    echo "dropped: $branch (merge failed: $(grep -m1 . "$err_file"))"
  fi
done

echo "train: $(git rev-parse --short HEAD)"
[ "$merged" -gt 0 ]
