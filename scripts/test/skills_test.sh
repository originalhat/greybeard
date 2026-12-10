#!/usr/bin/env bash
# Every skill must load as a slash command in bb for every provider.
# bb (and the shared SKILL.md format) skips a skill whose name doesn't match its
# directory or whose description is longer than 1024 characters.
# Run: bash scripts/test/skills_test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MAX=1024
passed=0
failed=0

frontmatter() { awk '/^---$/{c++; next} c==1' "$1"; }
field() { frontmatter "$1" | awk -v k="$2" '$0 ~ "^"k":" {f=1; sub("^"k":[ >|-]*", ""); print; next} f && /^[a-z_-]+:/ {f=0} f' | tr -s ' \n' ' ' | sed 's/^ //; s/ $//'; }

for skill in "$ROOT"/skills/*/SKILL.md; do
  dir="$(basename "$(dirname "$skill")")"
  git -C "$ROOT" ls-files --error-unmatch "$skill" >/dev/null 2>&1 || continue
  name="$(field "$skill" name)"
  description="$(field "$skill" description)"
  length=${#description}
  if [ "$name" != "$dir" ]; then
    failed=$((failed + 1)); echo "FAIL $dir: name is [$name]"
  elif [ "$length" -eq 0 ]; then
    failed=$((failed + 1)); echo "FAIL $dir: no description"
  elif [ "$length" -gt "$MAX" ]; then
    failed=$((failed + 1)); echo "FAIL $dir: description is $length characters (max $MAX)"
  else
    passed=$((passed + 1)); echo "ok   $dir ($length)"
  fi
done

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
