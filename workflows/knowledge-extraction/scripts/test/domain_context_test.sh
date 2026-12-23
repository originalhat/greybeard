#!/usr/bin/env bash
# Behavior tests for domain-context.py. Run: bash workflows/knowledge-extraction/scripts/test/domain_context_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../domain-context.py"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/domain-context-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  SRC="$GREYBEARD_DATA/sources/app"
  KB="$GREYBEARD_DATA/output/knowledge-extraction/app"
  mkdir -p "$SRC" "$KB/domains"

  cd "$SRC" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  mkdir -p app/models app/workers/onboarding_drip domains/claims/models domains/claims/lib
  printf 'class Payment\n  def total\n  end\n\n  def omit_from_eob?\n    true\n  end\nend\n' > app/models/payment.rb
  printf 'class Claim\n  def gone_method\n  end\nend\n' > domains/claims/models/claim.rb
  echo 'class Welcome; end' > app/workers/onboarding_drip/welcome_worker.rb
  echo 'class StediPlanFileGenerator; end' > domains/claims/lib/stedi_plan_file_generator.rb
  echo 'class Unrelated; end' > app/models/unrelated.rb
  git add -A && git commit -q -m "initial"
  EXTRACTED="$(git rev-parse HEAD)"
  git update-ref refs/remotes/origin/main HEAD

  cat > "$KB/.extraction-state.json" <<EOF
{ "repo": "app", "last_extracted_sha": "$EXTRACTED", "last_extracted_at": "2026-11-21T00:00:00Z" }
EOF

  cat > "$KB/domains/claims.md" <<'EOF'
# Domain: Claims

## Key Business Rules

### Rule: paperless-skips-paper
**Confidence:** `HIGH`
**Location:** [`app/models/payment.rb:L5-L7`](../../sources/app/app/models/payment.rb) (`omit_from_eob?`)

**The rule:**
Paperless members get no paper EOB.

**Why:**
Paper costs money and they read it online.

**Evidence:**
- EVIDENCE-SHOULD-NOT-PRINT

**Watch out for:**
Dependents follow the subscriber.

---

### Rule: claim-thing
**Confidence:** `MED`
**Location:** `/domains/claims/models/claim.rb:2-3` (`gone_method`)

**The rule:**
Claim rule text.

---

### Rule: drip-emails
**Confidence:** `HIGH`
**Location:** `app/workers/onboarding_drip/*.rb`

**The rule:**
Drip rule text.

---

### Rule: plan-file
**Confidence:** `LOW`
**Location:** `domains/claims/lib/plan_file_generator.rb:95-110`; `stedi_plan_file_generator.rb:119-122`

**The rule:**
Plan file rule text.

---

### Rule: unrelated-rule
**Confidence:** `HIGH`
**Location:** `app/models/unrelated.rb:1`

**The rule:**
UNRELATED-SHOULD-NOT-PRINT

---

### Rule: gem-pin
**Confidence:** `HIGH`
**Location:** [`Gemfile:L107-L112`](../../Gemfile#L107)

**The rule:**
The poller gem stays pinned.

---

# STRAY-HEADING-SHOULD-NOT-PRINT

## Data This Domain Owns
EOF

  cat > "$KB/open-questions.md" <<'EOF'
# Open Questions: app

## Claims Domain

### Q-CLMS-001: Does paper stop for dependents?

**Domain:** Claims
**Priority:** `High`
**Status:** `open`

#### Context

**Code location:** `app/models/payment.rb:5-7`

#### The Question

Should a dependent with their own login decide for themselves?

#### Evidence Gathered

- QUESTION-EVIDENCE-SHOULD-NOT-PRINT

---

### Q-CLMS-002: Already settled

**Domain:** Claims
**Priority:** `Low`
**Status:** `answered`

**Code location:** `app/models/payment.rb:1`

#### The Question

ANSWERED-SHOULD-NOT-PRINT

---

## Catch-Up Questions

#### Q-017: Short-format question
**Status:** Open · **sharpened 2026-09-10** · **Domain:** claims · **Date raised:** 2026-07-21
Is the welcome drip in `app/workers/onboarding_drip/welcome_worker.rb` meant to skip trial accounts?

#### Q-018: Long-format question
**Status:** Answered
**Priority:** Medium

**Context:** `app/workers/onboarding_drip/welcome_worker.rb` sends it.

**Question:** SHORT-ANSWERED-SHOULD-NOT-PRINT
EOF

  cat > "$KB/ubiquitous-language.md" <<'EOF'
# Ubiquitous Language: app

### Ineligible Amount

**Definition:** The part of the bill above the allowed amount.

**Where Used:**
- `app/models/payment.rb`

---

### Unrelated Term

**Definition:** TERM-SHOULD-NOT-PRINT

**Where Used:**
- `app/models/unrelated.rb`

---
EOF
}

context() { python3 "$SCRIPT" "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { grep -qF -- "$1" "$WORK/out" && fail "expected output not to contain [$1]"; true; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
}

prints_the_rules_that_name_a_file_without_their_evidence() {
  context app app/models/payment.rb
  assert_out_contains "### Rule: paperless-skips-paper (claims.md, HIGH)"
  assert_out_contains "Paperless members get no paper EOB."
  assert_out_contains "Paper costs money and they read it online."
  assert_out_contains "Dependents follow the subscriber."
  assert_out_lacks "EVIDENCE-SHOULD-NOT-PRINT"
  assert_out_lacks "UNRELATED-SHOULD-NOT-PRINT"
  assert_out_contains "exit 0"
}

matches_leading_slash_glob_and_bare_filename_locations() {
  context app domains/claims/models/claim.rb app/workers/onboarding_drip/welcome_worker.rb domains/claims/lib/stedi_plan_file_generator.rb
  assert_out_contains "### Rule: claim-thing (claims.md, MED)"
  assert_out_contains "### Rule: drip-emails (claims.md, HIGH)"
  assert_out_contains "### Rule: plan-file (claims.md, LOW)"
  assert_out_lacks "paperless-skips-paper"
}

lists_open_questions_on_the_file_but_not_answered_ones() {
  context app app/models/payment.rb
  assert_out_contains "### Q-CLMS-001: Does paper stop for dependents? (High, open)"
  assert_out_contains "Should a dependent with their own login decide for themselves?"
  assert_out_lacks "QUESTION-EVIDENCE-SHOULD-NOT-PRINT"
  assert_out_lacks "ANSWERED-SHOULD-NOT-PRINT"
}

lists_terms_used_in_the_file() {
  context app app/models/payment.rb
  assert_out_contains "- **Ineligible Amount**: The part of the bill above the allowed amount."
  assert_out_lacks "TERM-SHOULD-NOT-PRINT"
}

reports_commits_to_the_file_since_extraction() {
  printf 'class Payment\n  def total\n  end\n\n\n  def omit_from_eob?\n    true\n  end\nend\n' > app/models/payment.rb
  git commit -qam "move it down a line" && git update-ref refs/remotes/origin/main HEAD
  context app app/models/payment.rb app/models/unrelated.rb
  assert_out_contains "app/models/payment.rb: 1 commit on origin/main since extraction"
  assert_out_lacks "app/models/unrelated.rb: "
}

reports_where_an_anchored_symbol_lives_now() {
  printf 'class Payment\n  def total\n  end\n\n\n  def omit_from_eob?\n    true\n  end\nend\n' > app/models/payment.rb
  git commit -qam "move it down a line" && git update-ref refs/remotes/origin/main HEAD
  context app app/models/payment.rb
  assert_out_contains 'Symbol: `omit_from_eob?` at app/models/payment.rb:6 on origin/main'
}

warns_when_an_anchored_symbol_is_gone() {
  printf 'class Claim\nend\n' > domains/claims/models/claim.rb
  git commit -qam "remove it" && git update-ref refs/remotes/origin/main HEAD
  context app domains/claims/models/claim.rb
  assert_out_contains 'Stale? `gone_method` is not in domains/claims/models/claim.rb on origin/main'
}

ends_a_rule_at_a_top_level_heading_and_reads_extensionless_files() {
  context app Gemfile
  assert_out_contains "### Rule: gem-pin (claims.md, HIGH)"
  assert_out_lacks "STRAY-HEADING-SHOULD-NOT-PRINT"
}

reads_short_format_questions_with_paths_in_their_text() {
  context app app/workers/onboarding_drip/welcome_worker.rb
  assert_out_contains "### Q-017: Short-format question (unrated, Open)"
  assert_out_contains "meant to skip trial accounts?"
  assert_out_lacks "SHORT-ANSWERED-SHOULD-NOT-PRINT"
}

finds_an_anchored_symbol_defined_as_a_hash_key() {
  printf 'class Payment\n  def props\n    { show_notice: true }\n  end\nend\n' > app/models/payment.rb
  git commit -qam "hash key" && git update-ref refs/remotes/origin/main HEAD
  sed -i.bak 's/(`omit_from_eob?`)/(`show_notice`)/' "$KB/domains/claims.md"
  context app app/models/payment.rb
  assert_out_contains 'Symbol: `show_notice` at app/models/payment.rb:3 on origin/main'
}

finds_anchors_that_are_named_but_not_defined_in_the_file() {
  mkdir -p db config
  printf 'CREATE TABLE subscriptions (\n    CONSTRAINT subscriptions_valid_dates CHECK ((starts_on < ends_on))\n);\n\nCREATE UNIQUE INDEX index_order_exports_one_in_flight ON order_exports (order_id);\n' > db/structure.sql
  printf 'candor_lists:\n  - primary\n' > config/navigator.yml
  printf 'class Payment\n  self.ignored_columns += ["old_id"]\n\n  after_create do\n  end\n\n  def omit_from_eob?\n  end\nend\n' > app/models/payment.rb
  git add -A && git commit -qm "names, not definitions" && git update-ref refs/remotes/origin/main HEAD
  cat >> "$KB/domains/claims.md" <<'EOF'

### Rule: one-fax-in-flight
**Location:** `db/structure.sql` (`index_order_exports_one_in_flight`), `db/structure.sql` (`subscriptions_valid_dates`)

### Rule: candor-lists
**Location:** `config/navigator.yml` (`candor_lists`)

### Rule: payment-callbacks
**Location:** `app/models/payment.rb` (`Payment.after_create`), `app/models/payment.rb` (`Payment.ignored_columns`)
EOF
  context app db/structure.sql config/navigator.yml app/models/payment.rb
  assert_out_contains 'Symbol: `index_order_exports_one_in_flight` at db/structure.sql:5 on origin/main'
  assert_out_contains 'Symbol: `subscriptions_valid_dates` at db/structure.sql:2 on origin/main'
  assert_out_contains 'Symbol: `candor_lists` at config/navigator.yml:1 on origin/main'
  assert_out_contains 'Symbol: `Payment.after_create` at app/models/payment.rb:4 on origin/main'
  assert_out_contains 'Symbol: `Payment.ignored_columns` at app/models/payment.rb:2 on origin/main'
  assert_out_lacks "Stale?"
}

prefers_the_definition_over_an_earlier_mention() {
  printf 'class Payment\n  before_save :omit_from_eob?\n\n  def omit_from_eob?\n  end\nend\n' > app/models/payment.rb
  git commit -qam "mention first" && git update-ref refs/remotes/origin/main HEAD
  context app app/models/payment.rb
  assert_out_contains 'Symbol: `omit_from_eob?` at app/models/payment.rb:4 on origin/main'
}

still_warns_when_only_a_longer_name_contains_the_anchor() {
  printf 'class Claim\n  def gone_method_v2\n  end\nend\n' > domains/claims/models/claim.rb
  git commit -qam "rename" && git update-ref refs/remotes/origin/main HEAD
  context app domains/claims/models/claim.rb
  assert_out_contains 'Stale? `gone_method` is not in domains/claims/models/claim.rb on origin/main'
}

says_so_when_nothing_is_recorded_for_the_files() {
  context app app/models/nothing_here.rb
  assert_out_contains "No recorded rules, questions or terms for these files."
  assert_out_contains "exit 0"
}

says_so_when_the_repo_has_no_knowledge_base() {
  context other_repo app/models/payment.rb
  assert_out_contains "No knowledge base for other_repo"
  assert_out_contains "exit 0"
}

it "prints the rules that name a file, without their evidence" prints_the_rules_that_name_a_file_without_their_evidence
it "matches leading-slash, glob and bare-filename locations" matches_leading_slash_glob_and_bare_filename_locations
it "lists open questions on the file, but not answered ones" lists_open_questions_on_the_file_but_not_answered_ones
it "lists terms used in the file" lists_terms_used_in_the_file
it "reports commits to the file since extraction" reports_commits_to_the_file_since_extraction
it "reports where an anchored symbol lives now" reports_where_an_anchored_symbol_lives_now
it "warns when an anchored symbol is gone" warns_when_an_anchored_symbol_is_gone
it "ends a rule at a top-level heading and reads extensionless files" ends_a_rule_at_a_top_level_heading_and_reads_extensionless_files
it "reads short-format questions with paths in their text" reads_short_format_questions_with_paths_in_their_text
it "finds an anchored symbol defined as a hash key" finds_an_anchored_symbol_defined_as_a_hash_key
it "finds anchors that are named but not defined in the file (indexes, constraints, YAML keys, Rails macros)" finds_anchors_that_are_named_but_not_defined_in_the_file
it "prefers the definition over an earlier mention" prefers_the_definition_over_an_earlier_mention
it "still warns when only a longer name contains the anchor" still_warns_when_only_a_longer_name_contains_the_anchor
it "says so when nothing is recorded for the files" says_so_when_nothing_is_recorded_for_the_files
it "says so when the repo has no knowledge base" says_so_when_the_repo_has_no_knowledge_base

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
