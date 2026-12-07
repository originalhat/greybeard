#!/usr/bin/env python3
"""Which kept review findings and nits on this branch has nobody acted on or decided?

Usage: open-findings.py <repo> <branch> [--head SHA]
  Run from inside the branch's checkout. --head defaults to HEAD.

Reads every run record for the branch in $GREYBEARD_DATA/output/code-review/<repo>/runs/.
A kept finding or nit is open until one of these happens:
  - a commit after the review touches one of its files
  - a line under `## Decisions` in its record names it (`- #N accepted — why`)
  - interactive review posted it, or the user dropped it there
  - a later round drops it
A finding raised in several rounds is listed once, from its newest record.

Exit 0: nothing open. Exit 1: open findings, listed. Exit 2: no run record for the branch.
"""

import argparse
import sys
from pathlib import Path

from run_records import Repo, read_runs


def reason(finding):
    pending = finding.run.pending.get(finding.number)
    if pending == "check":
        return "data check never run"
    if pending == "decision":
        return "product decision pending"
    if finding.nit:
        return "nit, no decision recorded"
    if finding.run.mode.startswith("interactive"):
        return "not posted to the author"
    return "no decision recorded"


def open_findings(runs, repo, head):
    latest, decided = {}, set()
    for run in runs:
        for row in run.rows:
            if row.dropped:
                latest.pop(row.key, None)
            elif (row.kept or row.nit) and row.reported:
                if row.number in run.decisions | run.posted | run.user_dropped:
                    decided.add(row.key)
                else:
                    latest[row.key] = row
    candidates = [f for key, f in latest.items() if key not in decided]
    return [f for f in candidates if repo.judge(f, head) != "changed"]


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("repo")
    parser.add_argument("branch")
    parser.add_argument("--head", default="HEAD")
    args = parser.parse_args()

    runs = read_runs(args.repo)
    runs = [r for r in runs if r.branch == args.branch]
    if not runs:
        print(f"No run record for {args.repo} {args.branch}.")
        return 2

    repo = Repo(Path.cwd())
    head = repo.git("rev-parse", args.head)
    found = open_findings(runs, repo, head)
    if not found:
        print(f"No open findings on {args.repo} {args.branch} ({len(runs)} run records).")
        return 0

    noun = "finding" if len(found) == 1 else "findings"
    print(f"{len(found)} open {noun} on {args.repo} {args.branch}:")
    for f in found:
        print(f"- #{f.number} {f.lens} `{f.location}` — {f.summary} — {reason(f)} (runs/{f.run.path.name})")
    print("Fix it, or add `- #N accepted | not a bug | left | follow-up <ticket> — why` under `## Decisions` in that record.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
