#!/usr/bin/env python3
"""The provider gate and the state of the ticket harvest (TICKET-HARVEST.md).

Usage:
  ticket-harvest.py gate
  ticket-harvest.py check <key|url> --resolved-at TIME
  ticket-harvest.py record <key|url> --resolved-at TIME [--taken REPO=N]...

gate exits 0 only when this bb thread runs on the provider named by BROKER_PROVIDER in
$GREYBEARD_DATA/overlays/broker.env. check exits 0 to harvest ("new", or "again" after a
later resolution) and 1 when this resolution was handled. record notes the ticket in
ticket-harvests.json, and in the .extraction-state.json of each repo that took facts,
and prints the files it wrote. Exit 2 is a usage or file error. Stdlib only.
"""
import argparse
import fcntl
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

KNOWLEDGE = Path("output") / "knowledge-extraction"
RUNS = KNOWLEDGE / "ticket-harvests.json"


class UsageError(Exception):
    pass


def data_dir():
    return Path(os.environ.get("GREYBEARD_DATA") or Path.home() / ".greybeard-data")


def approved_provider():
    env = data_dir() / "overlays" / "broker.env"
    if not env.exists():
        return ""
    found = re.search(r"^BROKER_PROVIDER=[\"']?([\w.-]+)", env.read_text(encoding="utf-8"), re.M)
    return found.group(1) if found else ""


def own_provider():
    thread = os.environ.get("BB_THREAD_ID")
    if not thread:
        return ""
    try:
        listed = subprocess.run(
            ["bb", "thread", "list", "--thread", thread, "--include-hidden", "--include-archived", "--json"],
            capture_output=True, text=True, timeout=60, check=True,
        )
        return next((t.get("providerId") for t in json.loads(listed.stdout) if t.get("id") == thread), "") or ""
    except (OSError, subprocess.SubprocessError, ValueError, TypeError, AttributeError):
        return ""


def gate():
    approved = approved_provider()
    if approved and own_provider() == approved:
        print("ok")
        return 0
    print("ticket-harvest: this thread is not on the PHI-approved provider (or it could not be checked)")
    return 1


def ticket_key(ticket):
    found = re.fullmatch(r"(?:https?://\S*/browse/)?([A-Z][A-Z0-9]*-\d+)(?:[/?#]\S*)?", ticket)
    if not found:
        raise UsageError("expected a ticket key or a /browse/<key> URL")
    return found.group(1)


def moment(text):
    # fromisoformat before 3.11 reads neither "Z" nor an offset without a colon.
    iso = re.sub(r"([+-]\d\d)(\d\d)$", r"\1:\2", re.sub(r"Z$", "+00:00", text))
    try:
        parsed = datetime.fromisoformat(iso)
    except ValueError:
        raise UsageError(f"not an ISO 8601 time: {text}")
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def load(path):
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        raise UsageError(f"{path} is not valid JSON; fix it by hand")


def save(path, content):
    scratch = path.with_name(f"{path.name}.tmp")
    scratch.write_text(json.dumps(content, indent=2) + "\n", encoding="utf-8")
    scratch.replace(path)


def check(key, resolved_at):
    current = moment(resolved_at)
    seen = load(data_dir() / RUNS).get(key)
    if not seen:
        print("new")
        return 0
    if current > moment(seen["resolved_at"]):
        print(f"again, last resolved {seen['resolved_at']}")
        return 0
    print(f"handled, harvested {seen['harvested_at']}")
    return 1


def taken_by_repo(pairs):
    taken = {}
    for pair in pairs:
        found = re.fullmatch(r"([\w-]+)=(\d+)", pair)
        if not found:
            raise UsageError(f"expected --taken <repo>=<count>, got {pair}")
        repo, count = found.group(1), int(found.group(2))
        if not (data_dir() / KNOWLEDGE / repo).is_dir():
            raise UsageError(f"no knowledge base for {repo}")
        if count:
            taken[repo] = count
    return taken


def record(key, resolved_at, pairs):
    moment(resolved_at)
    taken = taken_by_repo(pairs)
    root = data_dir()
    (root / KNOWLEDGE).mkdir(parents=True, exist_ok=True)
    harvested_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    def entry(count):
        return {"harvested_at": harvested_at, "resolved_at": resolved_at, "taken": count}

    # One thread per ticket, so several can record at once; the lock is on the directory.
    lock = os.open(root / KNOWLEDGE, os.O_RDONLY)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        writes = []
        for repo, count in sorted(taken.items()):
            path = KNOWLEDGE / repo / ".extraction-state.json"
            state = load(root / path) or {"repo": repo}
            state.setdefault("ticket_harvests", {})[key] = entry(count)
            writes.append((path, state))
        runs = load(root / RUNS)
        runs[key] = entry(sum(taken.values()))
        writes.append((RUNS, runs))
        for path, content in writes:
            save(root / path, content)
            print(path)
    finally:
        os.close(lock)
    return 0


def main():
    parser = argparse.ArgumentParser(prog="ticket-harvest.py", description="Ticket harvest gate and state.")
    verbs = parser.add_subparsers(dest="verb", required=True)
    verbs.add_parser("gate")
    for name in ("check", "record"):
        verb = verbs.add_parser(name)
        verb.add_argument("ticket")
        verb.add_argument("--resolved-at", required=True)
        if name == "record":
            verb.add_argument("--taken", action="append", default=[], metavar="REPO=N")
    args = parser.parse_args()

    try:
        if args.verb == "gate":
            return gate()
        key = ticket_key(args.ticket)
        if args.verb == "check":
            return check(key, args.resolved_at)
        return record(key, args.resolved_at, args.taken)
    except (UsageError, OSError) as error:
        print(f"ticket-harvest: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
