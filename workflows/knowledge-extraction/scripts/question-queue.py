#!/usr/bin/env python3
"""Pick the open questions to work on next, and remember which were tried.

Usage:
  question-queue.py next <repo> [--limit N] [--max-reserved M] [--cooldown-days D] [--with-parked needs-data] [--source-added NAME]
  question-queue.py record <repo> <Q-id> <outcome> [--settled-by NAME] [--sources-tried a,b,c]
  question-queue.py list <repo> --outcome <outcome>
  question-queue.py status [<repo>] | status --scorecard
  question-queue.py queued [<repo>]
  question-queue.py finish --verdicts N --demoted M [--refusals R] [--broker on|off]
  question-queue.py pause <repo|all> "<reason>"
  question-queue.py paused [<repo>]
  question-queue.py defects [<repo>] [--min critical|high|medium|low] [--since YYYY-MM-DD]

Reads $GREYBEARD_DATA/output/knowledge-extraction/<repo>/open-questions.md and keeps
attempts in question-attempts.json beside it. A question tried within the cooldown is
skipped, a parked one (needs-data, needs-person) stays out, and either comes back as
soon as its text changes.

queued lists the requests waiting for the broker, oldest first. finish logs a run in
answer-runs.json and pauses all answer runs when too many of its verdicts were demoted.
paused exits 1 while a pause file exists. defects lists every **Likely defect** note,
most severe first; one with no severity shows as unrated and passes any --min. Stdlib only.
"""
import argparse
import hashlib
import importlib.util
import json
import os
import re
import sys
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

PRIORITIES = ["Critical", "High", "Medium", "Low"]
RESERVED_AUDIENCE = re.compile(r"legal|compliance|security|finance", re.IGNORECASE)
OUTCOMES = ["answered", "partial", "moot", "needs-data", "needs-person", "no-change"]
PARKED = {"needs-data", "needs-person"}
PAUSE_FILE = ".answer-paused"
DEMOTION_LIMIT_PERCENT = 30
SCORECARD_DAYS = 14
SEVERITIES = ["critical", "high", "medium", "low"]
DEFECT_RE = re.compile(r"\*\*Likely defect \(([^)]*)\):\*\*\s*(.*)")


def load_domain_context():
    spec = importlib.util.spec_from_file_location("domain_context", Path(__file__).with_name("domain-context.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


records = load_domain_context()


def knowledge_root():
    data = Path(os.environ.get("GREYBEARD_DATA") or Path.home() / ".greybeard-data")
    return data / "output" / "knowledge-extraction"


def knowledge_base(repo):
    return knowledge_root() / repo


def all_repos():
    return sorted(p.parent.name for p in knowledge_root().glob("*/open-questions.md"))


def field(body, *names):
    for name in names:
        m = re.search(rf"\*\*{name}:\*\*\s*([^·\n]*)", body)
        if m:
            return m.group(1).replace("*", "").replace("`", "").strip()
    return ""


def priority_of(body):
    m = re.match(r"[A-Za-z]*", field(body, "Priority"))
    priority = m.group(0).capitalize()
    return priority if priority in PRIORITIES else ""


def parse_questions(kb):
    questions = {}
    for q in records.parse_questions(kb, include_closed=True):
        body = "\n".join(q["full"]).strip()
        questions.setdefault(q["id"], {
            "id": q["id"],
            "title": q["title"],
            "line": q["line"],
            "status": field(body, "Status").lower(),
            "priority": priority_of(body),
            "domain": field(body, "Domain"),
            "audience": field(body, "Audience"),
            "raised": field(body, "Raised", "Date raised"),
            "digest": hashlib.sha1(body.encode()).hexdigest()[:12],
        })
    return list(questions.values())


def is_open(question):
    return question["status"].startswith(("open", "partial"))


def load_json(path, empty):
    return json.loads(path.read_text()) if path.exists() else empty


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def load_attempts(kb):
    return load_json(kb / "question-attempts.json", {})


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


def brought_back(question, attempts, queued, args):
    attempt = unchanged_attempt(question, attempts)
    if not attempt or attempt["outcome"] not in PARKED:
        return False
    if attempt["outcome"] in args.with_parked and question["id"] not in queued:
        return True
    return bool(args.source_added) and args.source_added not in attempt.get("sources_tried", [])


def queue_entries(repo):
    entries = []
    for path in (knowledge_base(repo) / "broker-queue").glob("*.md"):
        stamp = re.search(r"^queued:\s*(\d{4}-\d{2}-\d{2})", path.read_text(), re.M)
        modified = path.stat().st_mtime
        queued = stamp.group(1) if stamp else date.fromtimestamp(modified).isoformat()
        entries.append({"queued": queued, "modified": modified, "repo": repo, "id": path.stem, "path": path})
    return sorted(entries, key=lambda e: (e["queued"], e["modified"], e["id"]))


def priority_rank(question):
    return PRIORITIES.index(question["priority"]) if question["priority"] else len(PRIORITIES)


def print_rows(questions):
    for q in questions:
        print("\t".join([
            q["id"], q["priority"] or "unrated", q["domain"] or "-", q["audience"] or "-",
            q["raised"] or "-", f"line {q['line']}", q["title"],
        ]))


def only_a_person_may_close(question):
    return question["priority"] == "Critical" or bool(RESERVED_AUDIENCE.search(question["audience"]))


def pick_batch(ready, limit, max_reserved):
    picked, reserved = [], 0
    for question in ready:
        if len(picked) == limit:
            break
        if only_a_person_may_close(question):
            if reserved == max_reserved:
                continue
            reserved += 1
        picked.append(question)
    return picked


def cmd_next(args, questions, attempts, kb):
    queued = {e["id"] for e in queue_entries(args.repo)}
    ready = [
        q for q in questions
        if is_open(q) and (eligible(q, attempts, args.today, args.cooldown_days)
                           or brought_back(q, attempts, queued, args))
    ]
    ready.sort(key=priority_rank)
    picked = ready if not args.limit else pick_batch(ready, args.limit, args.max_reserved)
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
    tried = set(attempts.get(question["id"], {}).get("sources_tried", []))
    tried.update(name.strip() for name in args.sources_tried.split(",") if name.strip())
    attempt = {
        "attempted_at": args.today.isoformat(),
        "outcome": args.outcome,
        "digest": question["digest"],
    }
    if args.settled_by:
        attempt["settled_by"] = args.settled_by
    if tried:
        attempt["sources_tried"] = sorted(tried)
    attempts[question["id"]] = attempt
    write_json(kb / "question-attempts.json", attempts)
    print(f"recorded {question['id']}: {args.outcome}")


def parse_defects(repo):
    defects = []
    for q in records.parse_questions(knowledge_base(repo), include_closed=True):
        in_fence = False
        for line in q["full"]:
            if line.lstrip().startswith("```"):
                in_fence = not in_fence
            m = None if in_fence else DEFECT_RE.search(line)
            if not m:
                continue
            tags = [tag.strip() for tag in m.group(1).split(",")]
            noted = next((tag for tag in tags if re.fullmatch(r"\d{4}-\d{2}-\d{2}", tag)), "")
            severity = next((tag.lower() for tag in tags if tag.lower() in SEVERITIES), "unrated")
            notes = [tag for tag in tags if tag not in ("agent", noted) and tag.lower() != severity]
            defects.append({
                "id": q["id"], "severity": severity, "noted": noted, "repo": repo,
                "status": field("\n".join(q["full"]), "Status").lower() or "-",
                "notes": ", ".join(notes) or "-", "text": m.group(2).strip(),
            })
    return defects


def severity_rank(defect):
    return SEVERITIES.index(defect["severity"]) if defect["severity"] in SEVERITIES else len(SEVERITIES)


def severity_counts(defects):
    counts = Counter(d["severity"] for d in defects)
    return ", ".join(f"{s} {counts[s]}" for s in SEVERITIES + ["unrated"] if counts[s])


def cmd_defects(args):
    defects = [d for repo in ([args.repo] if args.repo else all_repos()) for d in parse_defects(repo)]
    if args.min:
        defects = [d for d in defects if severity_rank(d) <= SEVERITIES.index(args.min) or d["severity"] == "unrated"]
    if args.since:
        defects = [d for d in defects if d["noted"] >= args.since.isoformat()]
    defects.sort(key=lambda d: (d["repo"], d["id"]))
    defects.sort(key=lambda d: d["noted"], reverse=True)
    defects.sort(key=severity_rank)
    counts = severity_counts(defects)
    print(f"# {len(defects)} likely defects" + (f" ({counts})" if counts else ""))
    for d in defects:
        print("\t".join([d["id"], d["severity"], d["noted"] or "-", d["repo"], d["status"], d["notes"], d["text"]]))


def tally(questions, attempts):
    """The open questions, those never tried, and how the tried ones ended."""
    open_questions = [q for q in questions if is_open(q)]
    outcomes = Counter()
    never = 0
    for q in open_questions:
        attempt = unchanged_attempt(q, attempts)
        if attempt:
            outcomes[attempt["outcome"]] += 1
        else:
            never += 1
    return open_questions, never, outcomes


def queue_summary(entries):
    return f"{len(entries)} (oldest {entries[0]['queued']})" if entries else "0"


def print_status(repo):
    kb = knowledge_base(repo)
    questions = parse_questions(kb)
    open_questions, never, outcomes = tally(questions, load_attempts(kb))
    by_priority = Counter(q["priority"] or "unrated" for q in open_questions)
    print(f"open: {len(open_questions)} (" + ", ".join(
        f"{p} {by_priority[p]}" for p in PRIORITIES + ["unrated"] if by_priority[p]) + ")")
    print(f"settled: {len(questions) - len(open_questions)}")
    print(f"never tried: {never}")
    print("tried, still open: " + (", ".join(
        f"{o} {outcomes[o]}" for o in OUTCOMES if outcomes[o]) or "none"))
    print(f"broker queue: {queue_summary(queue_entries(repo))}")


def pause_reasons(repo=None):
    folders = [knowledge_root()] + [knowledge_base(r) for r in ([repo] if repo else all_repos())]
    reasons = []
    for folder in folders:
        path = folder / PAUSE_FILE
        if path.exists():
            scope = "" if folder == knowledge_root() else f"{folder.name}: "
            reasons += [scope + line for line in path.read_text().splitlines() if line.strip()]
    return reasons


def load_runs():
    return load_json(knowledge_root() / "answer-runs.json", [])


def print_scorecard(today):
    print(f"## Scorecard {today.isoformat()}\n\nOpen questions:")
    awaiting, queues = [], []
    for repo in all_repos():
        kb = knowledge_base(repo)
        questions = parse_questions(kb)
        open_questions, never, outcomes = tally(questions, load_attempts(kb))
        counts = [f"never tried {never}"] if never else []
        counts += [f"{o} {outcomes[o]}" for o in OUTCOMES if outcomes[o]]
        print(f"- {repo}: open {len(open_questions)}" + (f" ({', '.join(counts)})" if counts else ""))
        awaiting += [f"{repo} {q['id']}" for q in questions if q["status"].startswith("answered (agent")]
        entries = queue_entries(repo)
        if entries:
            queues.append(f"{repo} {queue_summary(entries)}")

    since = today - timedelta(days=SCORECARD_DAYS)
    runs = [r for r in load_runs() if since < date.fromisoformat(r["date"]) <= today]
    verdicts = sum(r["verdicts"] for r in runs)
    demoted = sum(r["demoted"] for r in runs)
    rate = f"{round(100 * demoted / verdicts)}% ({demoted} of {verdicts} verdicts)" if verdicts else "not recorded"
    window = f"last {SCORECARD_DAYS} days"

    print(f"agent answers awaiting review: {len(awaiting)}" + (f" ({', '.join(awaiting)})" if awaiting else ""))
    print(f"demotion rate, {window}: {rate}")
    print(f"phi-lint refusals, {window}: {sum(r['refusals'] for r in runs)}")
    print(f"runs signed in, {window}: {sum(r['broker'] == 'on' for r in runs)} of {len(runs)}")
    print(f"broker queue: {', '.join(queues) or 'empty'}")
    defects = [d for repo in all_repos() for d in parse_defects(repo)]
    counts = severity_counts(defects)
    print(f"likely defects: {len(defects)}" + (f" ({counts})" if counts else ""))
    print(f"paused: {'; '.join(pause_reasons()) or 'no'}")


def cmd_status(args):
    if args.scorecard:
        print_scorecard(args.today)
    elif args.repo:
        if has_questions(args.repo):
            print_status(args.repo)
    else:
        for repo in all_repos():
            print(f"## {repo}")
            print_status(repo)


def cmd_queued(args):
    entries = [e for repo in ([args.repo] if args.repo else all_repos()) for e in queue_entries(repo)]
    entries.sort(key=lambda e: (e["queued"], e["modified"], e["id"]))
    print(f"# {len(entries)} queued for the broker, oldest first")
    open_ids = {}
    for e in entries:
        repo = e["repo"]
        if repo not in open_ids:
            open_ids[repo] = {q["id"] for q in parse_questions(knowledge_base(repo)) if is_open(q)}
        state = "open" if e["id"] in open_ids[repo] else "closed"
        print("\t".join([e["queued"], repo, e["id"], state, str(e["path"])]))


def pause(folder, reason, today):
    folder.mkdir(parents=True, exist_ok=True)
    with open(folder / PAUSE_FILE, "a") as f:
        f.write(f"{today.isoformat()}: {' '.join(reason.split())}\n")


def cmd_pause(args):
    if args.repo != "all" and not has_questions(args.repo):
        sys.exit(2)
    folder = knowledge_root() if args.repo == "all" else knowledge_base(args.repo)
    pause(folder, args.reason, args.today)
    print(f"paused: delete {folder / PAUSE_FILE} to resume")


def cmd_paused(args):
    reasons = pause_reasons(args.repo)
    if not reasons:
        print("not paused")
        return
    print("\n".join(reasons))
    sys.exit(1)


def cmd_finish(args):
    if not 0 <= args.demoted <= args.verdicts:
        print("--demoted must be between 0 and --verdicts", file=sys.stderr)
        sys.exit(2)
    root = knowledge_root()
    root.mkdir(parents=True, exist_ok=True)
    run = {"date": args.today.isoformat(), "verdicts": args.verdicts, "demoted": args.demoted,
           "refusals": args.refusals, "broker": args.broker}
    write_json(root / "answer-runs.json", load_runs() + [run])
    if args.demoted * 100 <= args.verdicts * DEMOTION_LIMIT_PERCENT:
        print(f"run logged: {args.demoted} of {args.verdicts} verdicts demoted")
        return
    reason = f"{args.demoted} of {args.verdicts} verdicts demoted in the check step (limit {DEMOTION_LIMIT_PERCENT}%)"
    pause(root, reason, args.today)
    print(f"paused all answer runs: {reason}")
    sys.exit(1)


def has_questions(repo):
    path = knowledge_base(repo) / "open-questions.md"
    if not path.exists():
        print(f"No open-questions.md for {repo} at {path}")
    return path.exists()


def on_questions(handler):
    def run(args):
        if has_questions(args.repo):
            kb = knowledge_base(args.repo)
            handler(args, parse_questions(kb), load_attempts(kb), kb)
    return run


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)

    def command(name, handler, repo=None):
        sub = commands.add_parser(name)
        if repo != "none":
            sub.add_argument("repo", nargs="?" if repo == "optional" else None)
        sub.set_defaults(handler=handler)
        return sub

    def takes_today(sub):
        sub.add_argument("--today", type=date.fromisoformat, default=date.today())

    sub = command("next", on_questions(cmd_next))
    sub.add_argument("--limit", type=int, default=0)
    sub.add_argument("--cooldown-days", type=int, default=30)
    sub.add_argument("--max-reserved", type=int, default=1)
    sub.add_argument("--with-parked", action="append", choices=sorted(PARKED), default=[])
    sub.add_argument("--source-added")
    takes_today(sub)

    sub = command("record", on_questions(cmd_record))
    sub.add_argument("question")
    sub.add_argument("outcome", choices=OUTCOMES)
    sub.add_argument("--settled-by")
    sub.add_argument("--sources-tried", default="")
    takes_today(sub)

    sub = command("list", on_questions(cmd_list))
    sub.add_argument("--outcome", choices=OUTCOMES, required=True)

    sub = command("status", cmd_status, repo="optional")
    sub.add_argument("--scorecard", action="store_true")
    takes_today(sub)

    command("queued", cmd_queued, repo="optional")

    sub = command("finish", cmd_finish, repo="none")
    sub.add_argument("--verdicts", type=int, required=True)
    sub.add_argument("--demoted", type=int, required=True)
    sub.add_argument("--refusals", type=int, default=0)
    sub.add_argument("--broker", choices=["on", "off"], default="off")
    takes_today(sub)

    sub = command("pause", cmd_pause)
    sub.add_argument("reason")
    takes_today(sub)

    command("paused", cmd_paused, repo="optional")

    sub = command("defects", cmd_defects, repo="optional")
    sub.add_argument("--min", choices=SEVERITIES)
    sub.add_argument("--since", type=date.fromisoformat)

    args = parser.parse_args()
    args.handler(args)


if __name__ == "__main__":
    main()
