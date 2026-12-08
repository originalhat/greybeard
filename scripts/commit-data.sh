#!/usr/bin/env bash
# Commit a workflow's own files in the private data repo, by path, and push.
# Usage: commit-data.sh "<message>" <path>...   (paths relative to $GREYBEARD_DATA, or absolute inside it)
# Never stages anything else, never stashes, rebases or force-pushes. A failed push leaves the commit local.
set -uo pipefail

if [ $# -lt 2 ]; then
  echo "usage: commit-data.sh \"<message>\" <path>..." >&2
  exit 64
fi

message="$1"; shift
data="$(cd "${GREYBEARD_DATA:-$HOME/.greybeard-data}" 2>/dev/null && pwd -P)" || {
  echo "commit-data: skipped, ${GREYBEARD_DATA:-$HOME/.greybeard-data} does not exist"
  exit 0
}

toplevel="$(git -C "$data" rev-parse --show-toplevel 2>/dev/null)"
if [ "$toplevel" != "$data" ]; then
  echo "commit-data: skipped, $data is not a git repo; files left uncommitted"
  exit 0
fi

paths=()
for p in "$@"; do
  case "$p" in
    /*) p="$(cd "$(dirname "$p")" 2>/dev/null && pwd -P)/$(basename "$p")"; p="${p#"$data"/}" ;;
  esac
  paths+=("$p")
done

git -C "$data" add -- "${paths[@]}" || exit 1
if git -C "$data" diff --cached --quiet -- "${paths[@]}"; then
  echo "commit-data: nothing to commit in ${paths[*]}"
  exit 0
fi

git -C "$data" commit -q -m "$message" -- "${paths[@]}" || exit 1
sha="$(git -C "$data" rev-parse --short HEAD)"

if ! git -C "$data" remote get-url origin >/dev/null 2>&1; then
  echo "commit-data: committed $sha; no origin, so not pushed"
  exit 0
fi

if git -C "$data" push -q origin HEAD 2>/dev/null; then
  echo "commit-data: committed and pushed $sha"
else
  echo "commit-data: committed $sha, push failed (origin may have moved); the commit is local"
fi
