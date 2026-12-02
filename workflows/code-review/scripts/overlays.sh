#!/usr/bin/env bash
# Lists the review overlays installed under $GREYBEARD_DATA/overlays/.
#
# An overlay is a directory holding an OVERLAY.md: run rules for its lenses,
# with optional frontmatter saying where those lenses live.
#
#   ---
#   source: sources/team-greybeard                    # relative to $GREYBEARD_DATA; default: the overlay dir
#   lenses: workflows/code-review/lenses/TEAM-*.md    # relative to source; default: lenses/*.md
#   context: workflows/code-review/context/TEAM-*.md  # relative to source; default: context/*.md
#   ---
#
# Output, one tab-separated line per file, overlays in name order:
#   source  <dir>     the overlay's root (a git clone to pull before reviewing, when it is one)
#   rules   <file>    its OVERLAY.md
#   lens    <file>
#   context <file>
# Problems go to stderr; the overlay is skipped and the exit status stays 0.
set -euo pipefail
shopt -s nullglob

data="${GREYBEARD_DATA:-$HOME/.greybeard-data}"
root="$data/overlays"
[ -d "$root" ] || exit 0

field() {
  awk -v key="$2" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    NR > 1 {
      split($0, kv, ":")
      if (kv[1] == key) {
        value = substr($0, length(key) + 2)
        sub(/[ \t]+#.*$/, "", value)
        gsub(/^[ \t]+|[ \t]+$/, "", value)
        print value
        exit
      }
    }
  ' "$1"
}

list() {
  local name="$1" kind="$2" source="$3" pattern="$4" explicit="$5" files file
  files=( "$source"/$pattern )
  if [ "${#files[@]}" -eq 0 ]; then
    [ -n "$explicit" ] && echo "overlay $name: no $kind matches $pattern" >&2
    return 0
  fi
  for file in "${files[@]}"; do
    [ -f "$file" ] && printf '%s\t%s\n' "$kind" "$file"
  done
  return 0
}

for dir in "$root"/*/; do
  dir="${dir%/}"
  manifest="$dir/OVERLAY.md"
  [ -f "$manifest" ] || continue
  name="$(basename "$dir")"

  source_rel="$(field "$manifest" source)"
  if [ -n "$source_rel" ]; then source="$data/$source_rel"; else source="$dir"; fi
  if [ ! -d "$source" ]; then
    echo "overlay $name: source $source not found; skipped" >&2
    continue
  fi

  lenses="$(field "$manifest" lenses)"
  context="$(field "$manifest" context)"

  printf 'source\t%s\n' "$source"
  printf 'rules\t%s\n' "$manifest"
  list "$name" lens "$source" "${lenses:-lenses/*.md}" "$lenses"
  list "$name" context "$source" "${context:-context/*.md}" "$context"
done
