#!/usr/bin/env bash
# Behavior tests for knowledge.py. Run: bash workflows/knowledge-extraction/scripts/test/knowledge_test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../knowledge.py"
passed=0
failed=0

setup() {
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/knowledge-test.XXXXXX")" || exit 1
  export GREYBEARD_DATA="$WORK/data"
  KE="$GREYBEARD_DATA/output/knowledge-extraction"
  KB="$KE/app"
  RUNBOOKS="$GREYBEARD_DATA/output/on-call/runbooks/app"
  INDEX="$GREYBEARD_DATA/index/knowledge.sqlite"
  SRC="$GREYBEARD_DATA/sources/app"
  mkdir -p "$SRC/app/models" "$KB/domains" "$KE/web" "$RUNBOOKS/billing"

  cd "$SRC" || exit 1
  git init -q -b main
  git config user.email test@example.com
  git config user.name Test
  git config commit.gpgsign false
  printf 'class Payment\n  def omit_from_statement?\n    true\n  end\nend\n' > app/models/payment.rb
  git add -A && git commit -q -m "initial"
  git update-ref refs/remotes/origin/main HEAD
  echo "{ \"last_extracted_sha\": \"$(git rev-parse HEAD)\", \"last_extracted_at\": \"2026-11-21T00:00:00Z\" }" > "$KB/.extraction-state.json"

  cat > "$KB/domains/billing.md" <<'EOF'
# Domain: Billing

**Last reviewed:** 2026-11-21

## What This Domain Does

Billing sends invoices and statements.

## Key Business Rules

### Rule: paperless-skips-paper
**Confidence:** `HIGH`
**Location:** `app/models/payment.rb:2-4` (`omit_from_statement?`)

**The rule:**
Paperless customers get no mailed statement.

```ruby
# a comment in a fence is not a heading
omit_from_statement?
```

**Why:**
Printing costs money.

**Evidence:**
- PR 12 added the EVIDENCEMARKER flag

---

### Rule: late-fee-grace (removed 2026-12-03)
**Confidence:** `MED`
**Location:** `app/models/late_fee.rb`

**The rule:**
A late fee waits ten days after the due date.

---

## Boundaries

**Writes to:**
- The ledger export, nightly

## Change Log

| 2026-11-21 | CHANGELOGNOISE |
EOF

  cat > "$KB/open-questions.md" <<'EOF'
# Open Questions: app

## Billing Domain

### Q-BILL-011: Do dependents keep getting paper?

**Domain:** Billing
**Priority:** `High`
**Status:** `open`
**Audience:** Product

#### Context

**Code location:** `app/models/payment.rb:2`

#### The Question

Should a dependent with their own login decide for themselves?

---

## Catch-Up Questions

#### Q-017: Trial accounts and the welcome drip
**Status:** Open · **sharpened 2026-09-10** · **Domain:** onboarding · **Date raised:** 2026-07-21
Is the welcome drip meant to skip trial accounts?

#### Q-018: Refund window
**Status:** Answered
**Domain:** billing
**Priority:** Medium
**Audience:** Legal, Product

**Context:** `app/models/refund.rb` allows thirty days.

**Question:** Is thirty days a legal requirement?

### Q-BILL-011: A second question that reused the number

**Domain:** Billing
**Status:** `open`

## Answered Questions

#### Q-001: Who may download a file ✓
**Answered by:** SME
**Answer:** Any signed-in staff member.
EOF

  cat > "$KB/ubiquitous-language.md" <<'EOF'
# Ubiquitous Language: app

## Terms

### Statement
**Category:** entity

**Definition:**
The monthly summary of what a customer was charged.

**Used in:**
- `app/models/payment.rb`

**Related terms:**
- [Paperless](#paperless)

---

### Paperless
**Definition:** A customer who chose to read online.

**Related Terms:** Autopay, Ledger

---

### Autopay
**Definition:** Charged without asking each time.

---

## Abbreviations

| Short | Means |
|-------|-------|
| GRC | grace period |
EOF

  cat > "$KE/web/open-questions.md" <<'EOF'
# Open Questions: web

### Q-017: Is the banner dismissible?
**Status:** Open
**Domain:** banners
EOF
  cat > "$KE/web/ubiquitous-language.md" <<'EOF'
# Ubiquitous Language: web

### Statement banner
**Definition:** The strip that says a new statement is ready.
EOF

  cat > "$RUNBOOKS/billing/stuck-invoice.md" <<'EOF'
# Invoice stuck unpaid after a wire transfer

**Symptom:**
The invoice stays open although money arrived.

```ruby
# READ-ONLY check
Invoice.open.count
```

## Verification

The invoice closes.
EOF
  cat > "$GREYBEARD_DATA/output/on-call/runbooks/app/INDEX.md" <<'EOF'
# On-Call Runbooks

| Scenario | Symptom keywords | File |
|----------|------------------|------|
| Stuck invoice | remittance mismatch | `billing/stuck-invoice.md` |
EOF
}

knowledge() { python3 "$SCRIPT" "$@" > "$WORK/out" 2>&1; echo "exit $?" >> "$WORK/out"; }
ids() { grep -v '^exit ' "$WORK/out" | cut -f1 | grep '/' | tr '\n' ' '; }
first_id() { head -1 "$WORK/out" | cut -f1; }

fail() {
  echo "    $1"
  sed 's/^/      | /' "$WORK/out"
  exit 1
}
assert_out_contains() { grep -qF -- "$1" "$WORK/out" || fail "expected output to contain [$1]"; }
assert_out_lacks() { grep -qF -- "$1" "$WORK/out" && fail "expected output not to contain [$1]"; true; }
assert_first() { [ "$(first_id)" = "$1" ] || fail "expected first hit [$1] but got [$(first_id)]"; }

it() {
  local name="$1"
  if ( setup && "$2" ); then
    passed=$((passed + 1)); echo "ok   $name"
  else
    failed=$((failed + 1)); echo "FAIL $name"
  fi
  rm -rf "${WORK:-/nonexistent}"
}

finds_a_rule_and_cites_where_it_is() {
  knowledge search "are paperless customers mailed a statement?" --kind rule
  assert_first "app/billing/rule/paperless-skips-paper"
  assert_out_contains $'rule\tHIGH\toutput/knowledge-extraction/app/domains/billing.md:11\tpaperless-skips-paper'
}

ranks_a_title_match_above_a_body_mention() {
  knowledge search "trial accounts"
  assert_first "app/Q-017"
}

narrows_a_search_by_repo_kind_status_and_limit() {
  knowledge search "statement" --repo web
  assert_out_contains "web/term/statement-banner"
  assert_out_lacks "app/"
  knowledge search "statement" --kind term
  assert_out_lacks "/rule/"
  knowledge search "dependents paper refund" --kind question --status open
  assert_out_contains "app/Q-BILL-011"
  assert_out_lacks "app/Q-018"
  knowledge search "statement" --limit 1
  [ "$(ids | wc -w | tr -d ' ')" = 1 ] || fail "expected one hit"
}

ranks_what_a_rule_says_above_what_its_evidence_mentions() {
  cat >> "$KB/domains/billing.md" <<'EOF'

### Rule: exports-run-nightly
**The rule:**
The export runs every night.

**Evidence:**
- surcharge surcharge surcharge seen in a fixture

### Rule: fees-on-cards
**The rule:**
Card payments carry a surcharge.
EOF
  knowledge search "surcharge"
  assert_first "app/billing/rule/fees-on-cards"
}

matches_the_other_words_developers_use_for_the_same_thing() {
  cat >> "$KB/domains/billing.md" <<'EOF'

### Rule: idle-sessions
**The rule:**
A customer is logged out after an hour.
EOF
  knowledge search "when does the app sign out"
  assert_first "app/billing/rule/idle-sessions"
}

says_which_domain_a_section_belongs_to() {
  knowledge search "what does billing write to" --kind section
  assert_first "app/billing/section/boundaries"
  assert_out_contains "billing: Boundaries"
}

says_so_when_nothing_matches() {
  knowledge search "zeppelin"
  assert_out_contains "No matches."
  assert_out_contains "exit 0"
}

marks_a_removed_rule_and_ranks_it_below_live_ones() {
  knowledge search "late fee grace"
  assert_out_contains "app/billing/rule/late-fee-grace"
  assert_out_contains "removed MED"
}

prints_a_full_entry_with_its_evidence() {
  knowledge get app/billing/rule/paperless-skips-paper
  assert_out_contains "output/knowledge-extraction/app/domains/billing.md:11"
  assert_out_contains "a comment in a fence is not a heading"
  assert_out_contains "Printing costs money."
  assert_out_contains "EVIDENCEMARKER"
  assert_out_lacks "late fee"
}

reads_all_three_question_layouts_and_answered_ones() {
  knowledge questions --repo app
  assert_out_contains $'app/Q-BILL-011\tquestion\topen High'
  assert_out_contains $'app/Q-017\tquestion\topen'
  assert_out_contains $'app/Q-018\tquestion\tanswered Medium'
  assert_out_contains $'app/Q-001\tquestion\tanswered'
}

qualifies_question_ids_by_repo_and_keeps_reused_ones_apart() {
  knowledge questions
  assert_out_contains "web/Q-017"
  assert_out_contains "app/Q-017"
  assert_out_contains "app/Q-BILL-011~2"
  knowledge get app/Q-BILL-011
  assert_out_contains "Do dependents keep getting paper?"
  assert_out_contains "A second question that reused the number"
}

filters_questions_by_domain_audience_and_status() {
  knowledge questions --domain billing --status open
  assert_out_contains "app/Q-BILL-011"
  assert_out_lacks "app/Q-017"
  assert_out_lacks "app/Q-018"
  knowledge questions --audience legal
  assert_out_contains "app/Q-018"
  assert_out_lacks "app/Q-BILL-011"
}

indexes_sections_but_not_the_change_log() {
  knowledge search "ledger export" --kind section
  assert_first "app/billing/section/boundaries"
  knowledge search "CHANGELOGNOISE"
  assert_out_contains "No matches."
  knowledge search "GRC grace" --kind section
  assert_first "app/glossary/section/abbreviations"
}

finds_a_runbook_by_heading_and_by_its_index_keywords() {
  knowledge search "remittance mismatch" --kind runbook
  assert_first "app/runbook/billing/stuck-invoice#invoice-stuck-unpaid-after-a-wire-transfer"
  knowledge get "app/runbook/billing/stuck-invoice#invoice-stuck-unpaid-after-a-wire-transfer"
  assert_out_contains "Invoice.open.count"
  knowledge search "invoice closes verification" --kind runbook
  assert_out_contains "app/runbook/billing/stuck-invoice#verification"
}

shows_what_is_recorded_for_a_file() {
  knowledge file app app/models/payment.rb
  assert_out_contains "app/billing/rule/paperless-skips-paper"
  assert_out_contains "app/Q-BILL-011"
  assert_out_contains "app/term/statement"
  assert_out_lacks "late-fee-grace"
  assert_out_contains "omit_from_statement?\` at app/models/payment.rb:2 on origin/main"
}

says_when_a_file_changed_since_extraction() {
  printf 'class Payment\nend\n' > app/models/payment.rb
  git commit -qam "drop the method" && git update-ref refs/remotes/origin/main HEAD
  knowledge file app app/models/payment.rb
  assert_out_contains "app/models/payment.rb: 1 commit on origin/main since extraction"
  assert_out_contains "Stale?"
}

defines_a_word_with_related_terms_from_every_repo() {
  knowledge term statement
  assert_out_contains "The monthly summary of what a customer was charged."
  assert_out_contains "web/term/statement-banner"
  assert_out_contains "app/term/paperless"
  knowledge term paperless
  assert_out_contains "app/term/autopay"
}

counts_what_is_indexed() {
  knowledge stats
  assert_out_contains $'app\trule 2'
  assert_out_contains "question 5"
  assert_out_contains $'web\t'
}

gives_json_when_asked() {
  knowledge search "paperless" --kind rule --json
  python3 -c 'import json,sys; hit=json.loads(open(sys.argv[1]).read().rsplit("exit",1)[0])[0]; assert hit["id"]=="app/billing/rule/paperless-skips-paper" and hit["line"]==11 and hit["anchors"], hit' "$WORK/out" || fail "bad json"
}

rebuilds_only_when_the_records_change() {
  knowledge build
  local before; before="$(ls -i "$INDEX")"
  knowledge stats
  [ "$(ls -i "$INDEX")" = "$before" ] || fail "rebuilt although nothing changed"
  printf '\n### Rule: invoices-are-monthly\n**Confidence:** `LOW`\n\n**The rule:**\nOne invoice a month.\n' >> "$KB/domains/billing.md"
  knowledge search "invoices monthly" --kind rule
  assert_first "app/billing/rule/invoices-are-monthly"
  rm "$KB/domains/billing.md"
  knowledge search "invoices monthly" --kind rule
  assert_out_contains "No matches."
  [ "$(ls "$GREYBEARD_DATA/index")" = "knowledge.sqlite" ] || fail "temp files left behind"
}

rebuilds_when_the_data_repo_moves_on() {
  git -C "$GREYBEARD_DATA" init -q -b main
  git -C "$GREYBEARD_DATA" -c user.email=t@example.com -c user.name=T -c commit.gpgsign=false commit -q --allow-empty -m one
  knowledge build
  local before; before="$(ls -i "$INDEX")"
  git -C "$GREYBEARD_DATA" -c user.email=t@example.com -c user.name=T -c commit.gpgsign=false commit -q --allow-empty -m two
  knowledge stats
  [ "$(ls -i "$INDEX")" != "$before" ] || fail "not rebuilt after a new commit"
}

replaces_an_index_it_cannot_read() {
  mkdir -p "$GREYBEARD_DATA/index"
  echo "not a database" > "$INDEX"
  knowledge search "paperless" --kind rule
  assert_first "app/billing/rule/paperless-skips-paper"
}

build_names_any_rule_or_question_heading_it_missed() {
  knowledge build
  assert_out_contains "not indexed: none"
  printf '\n##### Q-099 without a colon\n' >> "$KB/open-questions.md"
  knowledge build
  assert_out_contains "not indexed: output/knowledge-extraction/app/open-questions.md"
  assert_out_contains "Q-099 without a colon"
}

scores_the_eval_queries_by_hit_at_three() {
  cat > "$KE/index-eval.json" <<'EOF'
[
  { "query": "do paperless customers get mail", "expect": ["app/billing/rule/paperless-skips-paper"] },
  { "query": "zeppelin", "expect": ["app/Q-017"] }
]
EOF
  knowledge eval
  assert_out_contains "hit@3: 1/2"
  assert_out_contains "miss: zeppelin"
}

says_so_when_there_is_no_knowledge() {
  export GREYBEARD_DATA="$WORK/empty"
  knowledge search "anything"
  assert_out_contains "No knowledge"
  assert_out_contains "exit 0"
}

it "finds a rule and cites where it is" finds_a_rule_and_cites_where_it_is
it "ranks a title match above a body mention" ranks_a_title_match_above_a_body_mention
it "narrows a search by repo, kind, status and limit" narrows_a_search_by_repo_kind_status_and_limit
it "ranks what a rule says above what its evidence mentions" ranks_what_a_rule_says_above_what_its_evidence_mentions
it "matches the other words developers use for the same thing" matches_the_other_words_developers_use_for_the_same_thing
it "says which domain a section belongs to" says_which_domain_a_section_belongs_to
it "says so when nothing matches" says_so_when_nothing_matches
it "marks a removed rule" marks_a_removed_rule_and_ranks_it_below_live_ones
it "prints a full entry with its evidence" prints_a_full_entry_with_its_evidence
it "reads all three question layouts and answered ones" reads_all_three_question_layouts_and_answered_ones
it "qualifies question ids by repo and keeps reused ones apart" qualifies_question_ids_by_repo_and_keeps_reused_ones_apart
it "filters questions by domain, audience and status" filters_questions_by_domain_audience_and_status
it "indexes sections and glossary tables, but not the change log" indexes_sections_but_not_the_change_log
it "finds a runbook by heading and by its index keywords" finds_a_runbook_by_heading_and_by_its_index_keywords
it "shows what is recorded for a file" shows_what_is_recorded_for_a_file
it "says when a file changed since extraction" says_when_a_file_changed_since_extraction
it "defines a word, with related terms from every repo" defines_a_word_with_related_terms_from_every_repo
it "counts what is indexed" counts_what_is_indexed
it "gives JSON when asked" gives_json_when_asked
it "rebuilds only when the records change" rebuilds_only_when_the_records_change
it "rebuilds when the data repo moves on" rebuilds_when_the_data_repo_moves_on
it "replaces an index it cannot read" replaces_an_index_it_cannot_read
it "build names any rule or question heading it missed" build_names_any_rule_or_question_heading_it_missed
it "scores the eval queries by hit@3" scores_the_eval_queries_by_hit_at_three
it "says so when there is no knowledge" says_so_when_there_is_no_knowledge

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
