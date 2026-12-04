#!/usr/bin/env python3
"""How often did a kept review finding lead to a change before its PR merged?

Usage: review-precision.py <repo> [--since YYYY-MM-DD] [--sample N] [--tsv] [--repo-dir PATH]
                            [--objects-from CHECKOUT ...]

Reads $GREYBEARD_DATA/output/code-review/<repo>/runs/*.md. For each kept or promoted
finding on a PR that merged, looks at the commits the PR added after the reviewed SHA
(leaving out main's commits and commits a rebase only rewrote) and sorts the finding into:

  changed    a later PR commit touched one of the finding's files
  unchanged  no later PR commit touched them
  unknown    the location named no file in the repo, or the SHA could not be fetched

A hand audit of 24 care_platform findings (2026-12-04) found changed ones fixed 14 of 16
times and unchanged ones not fixed 7 of 8. Unchanged is not the same as wrong: most were
accepted product calls, ask-user findings nobody answered, falsifiers never run, or
findings never posted to the author. The sample is for a human to tell which. A finding
reviewed at the PR's final commit is marked final-commit: nobody pushed after the review.

Uses $GH (default gh) for PR lookups and the clone at $GREYBEARD_DATA/sources/<repo> unless --repo-dir is given. Reviewed commits that were
amended before the push live only in the checkout they were made in; --objects-from
reads that checkout's objects without fetching into or changing it.
"""

import argparse
import os
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

from run_records import Repo, read_runs

HERE = Path(__file__).resolve().parent
LENS_ALIASES = {
    "SOC": "SEPARATION-OF-CONCERNS", "PARITY": "BEHAVIORAL-PARITY", "BEHAVIORAL": "BEHAVIORAL-PARITY",
    "A11Y": "ACCESSIBILITY", "CONTRACT": "CLIENT-SERVER-DATA-CONTRACT",
    "CS-CONTRACT": "CLIENT-SERVER-DATA-CONTRACT", "DATA-CONTRACT": "CLIENT-SERVER-DATA-CONTRACT",
    "CLIENT-SERVER-CONTRACT": "CLIENT-SERVER-DATA-CONTRACT", "EXT-INTEGRATION": "EXTERNAL-INTEGRATION-RESILIENCE",
    "EXT-RESILIENCE": "EXTERNAL-INTEGRATION-RESILIENCE", "OPP": "OPPORTUNISTIC-REFACTOR",
    "OPP-REFACTOR": "OPPORTUNISTIC-REFACTOR", "N+1": "N-PLUS-ONE-QUERY", "HOOKS": "REACT-HOOKS",
    "STATE": "REACT-STATE", "TS-DEFENSIVE": "TYPESCRIPT-DEFENSIVE-CODE", "TS-SAFETY": "TYPESCRIPT-TYPE-SAFETY",
    "TS-TYPE-SAFETY": "TYPESCRIPT-TYPE-SAFETY", "TYPE-SAFETY": "TYPESCRIPT-TYPE-SAFETY",
    "JOBS": "JOB-CONFIGURATION",
}
CONTEXT_WORDS = {"CONTEXT", "CLAUDE.LOCAL", "CLAUDE.LOCAL.MD", "README", "SECURITY-CONTEXT"}
VERDICTS = ("changed", "unchanged", "unknown")

def known_names(data):
    def names(*dirs, suffix):
        return {p.stem.upper().removesuffix(suffix) for d in dirs if d.is_dir() for p in d.glob("*.md")} - {"AGENTS"}
    overlays = data / "overlays" / "code-review"
    lenses = names(HERE.parent / "lenses", overlays / "lenses", suffix="-REVIEWER")
    contexts = names(HERE.parent / "context", overlays / "context", suffix="") | CONTEXT_WORDS
    return lenses, contexts


def normalize_lenses(raw, lenses, contexts):
    """'TRIGGER / SOC (side note), GOTCHYAS' -> ['TRIGGER-COVERAGE', 'SEPARATION-OF-CONCERNS', 'context']"""
    found = []
    for token in re.split(r"[/,+]| and ", re.sub(r"\([^)]*\)", "", raw)):
        token = token.strip().upper().removesuffix(".MD")
        token = re.sub(r"^CONTEXT\b.*", "CONTEXT", token)
        if not token:
            continue
        if token in contexts or token.startswith("CONTEXT"):
            name = "context"
        elif token in lenses:
            name = token
        elif token in LENS_ALIASES:
            name = LENS_ALIASES[token]
        else:
            prefixed = [lens for lens in lenses if lens.startswith(token)]
            name = prefixed[0] if len(prefixed) == 1 else token
        if name not in found:
            found.append(name)
    return found or [raw]


def plural(count, word):
    return f"{count} {word}" + ("" if count == 1 else "s")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("repo")
    parser.add_argument("--since")
    parser.add_argument("--sample", type=int, default=15)
    parser.add_argument("--tsv", action="store_true")
    parser.add_argument("--repo-dir")
    parser.add_argument("--objects-from", action="append", default=[])
    args = parser.parse_args()

    data = Path(os.environ.get("GREYBEARD_DATA", Path.home() / ".greybeard-data"))
    repo = Repo(Path(args.repo_dir) if args.repo_dir else data / "sources" / args.repo, os.environ.get("GH", "gh"),
                args.objects_from)
    lenses, contexts = known_names(data)

    runs = read_runs(args.repo)
    runs = [r for r in runs if not args.since or (r.date and r.date >= args.since)]

    findings, seen, merged_prs = [], set(), set()
    no_pr = unmerged = unfetched = 0
    user_drops = sum(r.user_drops for r in runs)
    for run in runs:
        if not run.findings:
            continue
        pr = repo.pr_for(run)
        if not pr:
            no_pr += 1
            continue
        if pr.get("state") != "MERGED":
            unmerged += 1
            continue
        number, head = pr["number"], pr["headRefOid"]
        fetched = bool(run.sha) and repo.ensure(number, run.sha, head)
        unfetched += 0 if fetched else 1
        for finding in run.findings:
            key = (number, *finding.key)
            if key in seen:
                continue
            seen.add(key)
            merged_prs.add(number)
            finding.pr = number
            finding.verdict = repo.judge(finding, head) if fetched else "unknown"
            finding.final_commit = head.startswith(run.sha) if run.sha else False
            findings.append(finding)

    if args.tsv:
        for f in findings:
            note = "final-commit" if f.final_commit else ""
            print("\t".join([f"#{f.pr}", f.lens, f.location, f.verdict, note, f.summary, f.run.path.name]))
        return

    totals = Counter(f.verdict for f in findings)
    judged = len(findings) - totals["unknown"]
    print(f"# Review precision — {args.repo}" + (f" since {args.since}" if args.since else ""))
    print()
    print(f"{plural(len(findings), 'kept finding')} on {plural(len(merged_prs), 'merged PR')} "
          f"(from {plural(len(runs), 'run record')}).")
    at_final = sum(1 for f in findings if f.verdict == "unchanged" and f.final_commit)
    for verdict in VERDICTS:
        share = f" ({100 * totals[verdict] / judged:.0f}% of judged)" if judged and verdict != "unknown" else ""
        final = f", {at_final} of them reviewed at the PR's final commit" if verdict == "unchanged" else ""
        print(f"- {verdict}: {totals[verdict]}{share}{final}")
    print()
    print(f"Skipped: {plural(unmerged, 'run')} on PRs that did not merge, {plural(no_pr, 'run')} with no PR found, "
          f"{plural(unfetched, 'run')} whose reviewed SHA could not be fetched.")
    print(f"{user_drops} dropped by the user in interactive review.")

    by_lens = defaultdict(Counter)
    for f in findings:
        for lens in normalize_lenses(f.lens, lenses, contexts):
            by_lens[lens][f.verdict] += 1
    print()
    print("A finding that names several lenses counts under each. Unchanged % is of judged (not unknown).")
    print()
    print("| Lens | Kept | Changed | Unchanged | Unknown | Unchanged % |")
    print("|------|------|---------|-----------|---------|-------------|")
    for lens, counts in sorted(by_lens.items(), key=lambda item: (-sum(item[1].values()), item[0])):
        judged_here = sum(counts.values()) - counts["unknown"]
        rate = f"{100 * counts['unchanged'] / judged_here:.0f}%" if judged_here else "–"
        print(f"| {lens} | {sum(counts.values())} | " + " | ".join(str(counts[v]) for v in VERDICTS) + f" | {rate} |")

    unchanged = [f for f in findings if f.verdict == "unchanged"][-args.sample:]
    if unchanged:
        print()
        print(f"## Unchanged sample (newest {len(unchanged)}): wrong, accepted, or never acted on?")
        print()
        for f in unchanged:
            final = " [final-commit]" if f.final_commit else ""
            print(f"- #{f.pr} {f.lens} `{f.location}` — {f.summary} ({f.run.path.name}){final}")


if __name__ == "__main__":
    sys.exit(main())
