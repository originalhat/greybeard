#!/usr/bin/env python3
"""Pick the open questions to work on next, and remember which were tried.

Usage:
  question-queue.py next <repo> [--limit N] [--cooldown-days D] [--today YYYY-MM-DD]
  question-queue.py record <repo> <Q-id> <outcome> [--today YYYY-MM-DD]
  question-queue.py list <repo> --outcome <outcome>
  question-queue.py status <repo> [--today YYYY-MM-DD]

Reads $GREYBEARD_DATA/output/knowledge-extraction/<repo>/open-questions.md and keeps
attempts in question-attempts.json beside it. A question tried within the cooldown is
skipped, a parked one (needs-data, needs-person) stays out, and either comes back as
soon as its text changes. Stdlib only.
"""
import argparse
import hashlib
import json
import os
import re
import sys
from collections import Counter
from datetime import date
from pathlib import Path

HEADING_RE = re.compile(r"^#{2,4} (?:Open Question: )?\[?(Q-[\w-]+)\]?:\s*(.+?)\s*$")
SECTION_RE = re.compile(r"^#{1,2} ")
PRIORITIES = ["Critical", "High", "Medium", "Low"]
OUTCOMES = ["answered", "partial", "moot", "needs-data", "needs-person", "no-change"]
PARKED = {"needs-data", "needs-person"}


def knowledge_base(repo):
    data = Path(os.environ.get("GREYBEARD_DATA", Path.home() / ".greybeard-data"))
    return data / "output" / "knowledge-extraction" / repo


def field(body, *names):
    for name in names:
        m = re.search(rf"\*\*{name}:\*\*\s*([^·\n]*)", body)
        if m:
            return m.group(1).replace("*", "").replace("`", "").strip()
    return ""


def parse_questions(path):
    questions, seen, current = [], set(), None
    for number, line in enumerate(path.read_text().splitlines(), 1):
        heading = HEADING_RE.match(line)
        if heading or SECTION_RE.match(line):
            current = None
        if heading and heading.group(1) not in seen:
            seen.add(heading.group(1))
            current = {"id": heading.group(1), "title": heading.group(2), "line": number, "lines": []}
            questions.append(current)
        elif current:
            current["lines"].append(line)
    for q in questions:
        body = "\n".join(q.pop("lines")).strip()
        priority = field(body, "Priority").capitalize()
        q.update(
            status=field(body, "Status").lower(),
            priority=priority if priority in PRIORITIES else "",
            domain=field(body, "Domain"),
            audience=field(body, "Audience"),
            raised=field(body, "Raised", "Date raised"),
            digest=hashlib.sha1(body.encode()).hexdigest()[:12],
        )
    return questions


def is_open(question):
    return question["status"].startswith(("open", "partial"))


def load_attempts(kb):
    path = kb / "question-attempts.json"
    return json.loads(path.read_text()) if path.exists() else {}


def unchanged_attempt(question, attempts):
    attempt = attempts.get(question["id"])
    return attempt if attempt and attempt["digest"] == question["digest"] else None


def eligible(question, attempts, today, cooldown_days):
    attempt = unchanged_attempt(question, attempts)
    if not attempt:
        return True
    if attempt["outcome"] in PARKED:
        return False
    return (today - date.fromisoformat(attempt["attempted_at"])).days >= cooldown_days


def priority_rank(question):
    return PRIORITIES.index(question["priority"]) if question["priority"] else len(PRIORITIES)


def print_rows(questions):
    for q in questions:
        print("\t".join([
            q["id"], q["priority"] or "unrated", q["domain"] or "-", q["audience"] or "-",
            q["raised"] or "-", f"line {q['line']}", q["title"],
        ]))


def cmd_next(args, questions, attempts, kb):
    ready = [q for q in questions if is_open(q) and eligible(q, attempts, args.today, args.cooldown_days)]
    ready.sort(key=priority_rank)
    picked = ready[: args.limit] if args.limit else ready
    print(f"# {len(picked)} of {len(ready)} ready ({sum(map(is_open, questions))} open) in {kb / 'open-questions.md'}")
    print_rows(picked)


def cmd_list(args, questions, attempts, kb):
    parked = []
    for q in questions:
        attempt = unchanged_attempt(q, attempts)
        if is_open(q) and attempt and attempt["outcome"] == args.outcome:
            parked.append(q)
    print(f"# {len(parked)} open with outcome {args.outcome}")
    print_rows(parked)


def cmd_record(args, questions, attempts, kb):
    question = next((q for q in questions if q["id"] == args.question), None)
    if not question:
        print(f"{args.question} is not in {kb / 'open-questions.md'}", file=sys.stderr)
        sys.exit(2)
    attempts[question["id"]] = {
        "attempted_at": args.today.isoformat(),
        "outcome": args.outcome,
        "digest": question["digest"],
    }
    (kb / "question-attempts.json").write_text(json.dumps(attempts, indent=2, sort_keys=True) + "\n")
    print(f"recorded {question['id']}: {args.outcome}")


def cmd_status(args, questions, attempts, kb):
    open_questions = [q for q in questions if is_open(q)]
    by_priority = Counter(q["priority"] or "unrated" for q in open_questions)
    outcomes = Counter()
    never = 0
    for q in open_questions:
        attempt = unchanged_attempt(q, attempts)
        if attempt:
            outcomes[attempt["outcome"]] += 1
        else:
            never += 1
    print(f"open: {len(open_questions)} (" + ", ".join(
        f"{p} {by_priority[p]}" for p in PRIORITIES + ["unrated"] if by_priority[p]) + ")")
    print(f"settled: {len(questions) - len(open_questions)}")
    print(f"never tried: {never}")
    print("tried, still open: " + (", ".join(
        f"{o} {outcomes[o]}" for o in OUTCOMES if outcomes[o]) or "none"))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)

    def command(name, handler):
        sub = commands.add_parser(name)
        sub.add_argument("repo")
        sub.set_defaults(handler=handler)
        return sub

    def takes_today(sub):
        sub.add_argument("--today", type=date.fromisoformat, default=date.today())

    sub = command("next", cmd_next)
    sub.add_argument("--limit", type=int, default=0)
    sub.add_argument("--cooldown-days", type=int, default=30)
    takes_today(sub)

    sub = command("record", cmd_record)
    sub.add_argument("question")
    sub.add_argument("outcome", choices=OUTCOMES)
    takes_today(sub)

    sub = command("list", cmd_list)
    sub.add_argument("--outcome", choices=OUTCOMES, required=True)

    takes_today(command("status", cmd_status))

    args = parser.parse_args()
    kb = knowledge_base(args.repo)
    path = kb / "open-questions.md"
    if not path.exists():
        print(f"No open-questions.md for {args.repo} at {path}")
        return
    args.handler(args, parse_questions(path), load_attempts(kb), kb)


if __name__ == "__main__":
    main()
