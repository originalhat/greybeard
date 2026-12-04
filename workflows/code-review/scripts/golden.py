#!/usr/bin/env python3
"""The review backtest's golden set: select cases, pin them in worktrees, score the grades.

Usage: golden.py cases [--lens LENS] [--ids ID,ID]   one TSV line per case: id repo base head lens
       golden.py prepare <id>                       fetches the case's commits, prints a worktree path at head
       golden.py cleanup <id>                       removes that worktree
       golden.py score <label> [--baseline LABEL]   writes and prints golden/runs/<label>/RESULTS.md;
                                                    the baseline defaults to the label in golden/BASELINE

Cases live in $GREYBEARD_DATA/output/code-review/golden/cases.json. Grades are
golden/runs/<label>/<id>.grade.json, written by the grader per templates/BACKTEST-GRADE.md.
"""

import argparse
import json
import os
import statistics
import subprocess
import sys
from pathlib import Path

VERDICTS = ("caught", "demoted", "dropped", "missed")


def data_dir():
    return Path(os.environ.get("GREYBEARD_DATA", Path.home() / ".greybeard-data"))


def golden_dir():
    return data_dir() / "output" / "code-review" / "golden"


def load_cases():
    return json.loads((golden_dir() / "cases.json").read_text())["cases"]


def find_case(case_id):
    for case in load_cases():
        if case["id"] == case_id:
            return case
    sys.exit(f"unknown case: {case_id}")


def git(path, *args, check=True):
    return subprocess.run(["git", "-C", str(path), *args], capture_output=True, text=True, check=check).stdout.strip()


def has_commit(clone, sha):
    return subprocess.run(["git", "-C", str(clone), "cat-file", "-e", f"{sha}^{{commit}}"],
                          capture_output=True).returncode == 0


def fetch(clone, ref):
    env = {k: v for k, v in os.environ.items() if k != "GIT_ALTERNATE_OBJECT_DIRECTORIES"}
    subprocess.run(["git", "-C", str(clone), "-c", "gc.auto=0", "-c", "maintenance.auto=false",
                    "fetch", "-q", "origin", ref], capture_output=True, env=env)


def worktree_path(case):
    return data_dir() / "sources" / f"{case['repo']}-golden-{case['id'].lower()}"


def cmd_cases(args):
    wanted = set(args.ids.split(",")) if args.ids else None
    cases = load_cases()
    known = {case["id"] for case in cases}
    for unknown in sorted((wanted or set()) - known):
        print(f"unknown case: {unknown}")
        return 2
    for case in cases:
        if wanted and case["id"] not in wanted:
            continue
        if args.lens and case["lens"] != args.lens:
            continue
        print("\t".join([case["id"], case["repo"], case["base"], case["head"], case["lens"]]))
    return 0


def cmd_prepare(args):
    case = find_case(args.id)
    clone = data_dir() / "sources" / case["repo"]
    for sha in (case["head"], case["base"]):
        if not has_commit(clone, sha):
            fetch(clone, f"pull/{case['pr']}/head")
        if not has_commit(clone, sha):
            fetch(clone, sha)
        if not has_commit(clone, sha):
            print(f"cannot fetch {sha} for {case['id']}")
            return 1
    path = worktree_path(case)
    if path.is_dir():
        git(path, "checkout", "-q", "--detach", case["head"])
    else:
        git(clone, "worktree", "prune")
        git(clone, "worktree", "add", "-q", "--detach", str(path), case["head"])
    print(path)
    print(f"base {case['base']}")
    return 0


def cmd_cleanup(args):
    case = find_case(args.id)
    clone = data_dir() / "sources" / case["repo"]
    path = worktree_path(case)
    if path.is_dir():
        git(clone, "worktree", "remove", "--force", str(path))
    git(clone, "worktree", "prune")
    return 0


def read_grades(label):
    grades = {}
    for path in sorted((golden_dir() / "runs" / label).glob("*.grade.json")):
        grade = json.loads(path.read_text())
        grades[grade["id"]] = grade
    return grades


def cmd_score(args):
    cases = load_cases()
    grades = read_grades(args.label)
    bad = [f"{g['id']}: unknown verdict {g['verdict']}" for g in grades.values() if g["verdict"] not in VERDICTS]
    if bad:
        print("\n".join(bad))
        return 2
    graded = [c for c in cases if c["id"] in grades]
    not_run = [c["id"] for c in cases if c["id"] not in grades]
    counts = {v: sum(1 for c in graded if grades[c["id"]]["verdict"] == v) for v in VERDICTS}
    kept = [grades[c["id"]].get("kept", 0) for c in graded]

    lines = [f"# Backtest — {args.label}", ""]
    lines.append(f"Caught {counts['caught']} of {len(graded)} · demoted {counts['demoted']} · "
                 f"dropped {counts['dropped']} · missed {counts['missed']}"
                 + (f" · not run: {', '.join(not_run)}" if not_run else ""))
    if kept:
        lines.append(f"Median kept findings per case: {statistics.median(kept):g}")
    lines += ["", "| Case | Lens that should own it | Verdict | Raised by | Kept | Note |",
              "|------|-------------------------|---------|-----------|------|------|"]
    for case in graded:
        g = grades[case["id"]]
        lines.append(f"| {case['id']} | {case['lens']} | {g['verdict']} | {g.get('raised_by') or '–'} | "
                     f"{g.get('kept', 0)} | {g.get('note', '')} |")

    accepted = golden_dir() / "BASELINE"
    if not args.baseline and accepted.is_file():
        args.baseline = accepted.read_text().strip()
    if args.baseline and args.baseline != args.label:
        before = read_grades(args.baseline)
        changed = [(c["id"], before[c["id"]]["verdict"], grades[c["id"]]["verdict"])
                   for c in graded if c["id"] in before and before[c["id"]]["verdict"] != grades[c["id"]]["verdict"]]
        regressions = [f"{i} {a} → {b}" for i, a, b in changed if a == "caught"]
        gains = [f"{i} {a} → {b}" for i, a, b in changed if b == "caught"]
        other = [f"{i} {a} → {b}" for i, a, b in changed if "caught" not in (a, b)]
        lines += ["", f"## Against {args.baseline}", "",
                  f"Regressions: {', '.join(regressions) or 'none'}",
                  f"Gains: {', '.join(gains) or 'none'}",
                  f"Other changes: {', '.join(other) or 'none'}"]

    text = "\n".join(lines) + "\n"
    (golden_dir() / "runs" / args.label / "RESULTS.md").write_text(text)
    print(text, end="")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    cases = sub.add_parser("cases")
    cases.add_argument("--lens")
    cases.add_argument("--ids")
    for name in ("prepare", "cleanup"):
        sub.add_parser(name).add_argument("id")
    score = sub.add_parser("score")
    score.add_argument("label")
    score.add_argument("--baseline")
    args = parser.parse_args()
    return {"cases": cmd_cases, "prepare": cmd_prepare, "cleanup": cmd_cleanup, "score": cmd_score}[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
