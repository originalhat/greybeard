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
reviewed at the PR's final commit is marked final-commit: nobody pushed after the review. Uses $GH (default gh) for PR lookups and the clone at
$GREYBEARD_DATA/sources/<repo> unless --repo-dir is given. Reviewed commits that were
amended before the push live only in the checkout they were made in; --objects-from
reads that checkout's objects without fetching into or changing it.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path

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

PATH_RE = re.compile(r"[A-Za-z0-9_./\[\]-]*[A-Za-z0-9_\]-]\.[A-Za-z0-9]+")
PR_URL_RE = re.compile(r"https://github\.com/[^/\s]+/[^/\s]+/pull/(\d+)")
FIELD_RE = re.compile(r"^\*\*(?P<name>[^*]+):\*\*\s*(?P<value>.*)$")


@dataclass
class Finding:
    lens: str
    summary: str
    location: str
    run: "Run"
    verdict: str = "unknown"
    final_commit: bool = False


@dataclass
class Run:
    path: Path
    branch: str = ""
    pr_url: str = ""
    sha: str = ""
    findings: list = field(default_factory=list)
    user_drops: int = 0

    @property
    def date(self):
        match = re.match(r"(\d{4}-\d{2}-\d{2})", self.path.name)
        return match.group(1) if match else ""


def is_kept(outcome):
    outcome = outcome.strip().lower()
    if outcome in ("kept", "promoted"):
        return True
    return outcome.startswith("kept (") and outcome != "kept (nit)"


def parse_run(path):
    run = Run(path=path)
    columns = None
    for line in path.read_text(errors="replace").splitlines():
        match = FIELD_RE.match(line)
        if match:
            name, value = match.group("name").strip(), match.group("value").strip()
            if name == "Branch":
                run.branch = value.strip("`")
            elif name == "PR":
                url = PR_URL_RE.search(value)
                run.pr_url = url.group(0) if url else ""
            elif name == "HEAD SHA":
                sha = re.search(r"[0-9a-f]{7,40}", value)
                run.sha = sha.group(0) if sha else ""
            continue
        if re.match(r"^- #\d+ dropped by user", line):
            run.user_drops += 1
            continue
        if not line.startswith("|"):
            columns = None if not line.strip() else columns
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        lowered = [cell.lower() for cell in cells]
        if "lens" in lowered and "outcome" in lowered:
            columns = {
                "lens": lowered.index("lens"),
                "summary": next((i for i, c in enumerate(lowered) if c.startswith("finding")), 2),
                "location": next((i for i, c in enumerate(lowered) if "file" in c or "location" in c), 3),
                "outcome": lowered.index("outcome"),
            }
            continue
        if columns is None or set(line.replace("|", "").strip()) <= set("-: "):
            continue
        if len(cells) <= max(columns.values()) or not is_kept(cells[columns["outcome"]]):
            continue
        run.findings.append(Finding(
            lens=cells[columns["lens"]],
            summary=cells[columns["summary"]],
            location=cells[columns["location"]].replace("`", ""),
            run=run,
        ))
    return run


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


def parse_paths(location):
    """'thing.rb:12-14, :30; other.rb' -> ['thing.rb', 'other.rb']"""
    paths = []
    for match in PATH_RE.finditer(location):
        if match.group(0) not in paths:
            paths.append(match.group(0))
    return paths


class Repo:
    def __init__(self, path, gh, objects_from=()):
        self.path = path
        self.gh = gh
        self.env = dict(os.environ)
        alternates = [self.objects_dir(checkout) for checkout in objects_from]
        if alternates:
            self.env["GIT_ALTERNATE_OBJECT_DIRECTORIES"] = os.pathsep.join(alternates)
        self.trees = {}
        self.branch_files = {}
        self.has_main = bool(self.git("rev-parse", "--verify", "-q", "origin/main", check=False))
        self.fetched = set()
        self.prs = {}
        remote = self.git("remote", "get-url", "origin", check=False)
        slug = re.search(r"github\.com[:/]([^/]+/[^/.]+)", remote)
        self.slug = slug.group(1) if slug else ""

    @staticmethod
    def objects_dir(checkout):
        common = subprocess.run(["git", "-C", str(checkout), "rev-parse", "--path-format=absolute", "--git-common-dir"],
                                capture_output=True, text=True, check=True).stdout.strip()
        return str(Path(common) / "objects")

    def git(self, *args, check=True):
        result = subprocess.run(["git", "-C", str(self.path), *args], capture_output=True, text=True, env=self.env)
        if check and result.returncode != 0:
            raise RuntimeError(result.stderr.strip())
        return result.stdout.strip() if result.returncode == 0 else ""

    def fetch(self, ref):
        # Never with the alternates: fetch would skip objects it can see there, and a gc it
        # triggers repacks with -l, dropping the clone's own copies of them.
        own_objects = {k: v for k, v in self.env.items() if k != "GIT_ALTERNATE_OBJECT_DIRECTORIES"}
        subprocess.run(["git", "-C", str(self.path), "-c", "gc.auto=0", "-c", "maintenance.auto=false",
                        "fetch", "-q", "origin", ref], capture_output=True, env=own_objects)

    def has_commit(self, sha):
        return subprocess.run(["git", "-C", str(self.path), "cat-file", "-e", f"{sha}^{{commit}}"],
                              capture_output=True, env=self.env).returncode == 0

    def ensure(self, number, *shas):
        if all(self.has_commit(sha) for sha in shas):
            return True
        if number not in self.fetched:
            self.fetched.add(number)
            self.fetch(f"pull/{number}/head")
        for sha in shas:
            if not self.has_commit(sha):
                self.fetch(sha)
        return all(self.has_commit(sha) for sha in shas)

    def pr_for(self, run):
        key = run.pr_url or run.branch
        if key not in self.prs:
            self.prs[key] = self.lookup_pr(run)
        return self.prs[key]

    def lookup_pr(self, run):
        fields = "number,state,headRefOid"
        repo_args = ["--repo", self.slug] if self.slug else []
        if run.pr_url:
            found = self.run_gh(["pr", "view", run.pr_url, "--json", fields])
            return found or None
        if not run.branch:
            return None
        found = self.run_gh(["pr", "list", "--head", run.branch, "--state", "all", "--json", fields, *repo_args])
        if not found:
            return None
        merged = [pr for pr in found if pr.get("state") == "MERGED"]
        return (merged or found)[0]

    def run_gh(self, args):
        result = subprocess.run([self.gh, *args], capture_output=True, text=True, cwd=self.path)
        if result.returncode != 0:
            return None
        try:
            return json.loads(result.stdout or "null")
        except json.JSONDecodeError:
            return None

    def resolve(self, sha, path):
        if sha not in self.trees:
            self.trees[sha] = self.git("ls-tree", "-r", "--name-only", sha).splitlines()
        files = self.trees[sha]
        if path in files:
            return path
        matches = [f for f in files if f.endswith("/" + path.lstrip("./"))]
        if len(matches) > 1:
            matches = [f for f in matches if f in self.changed_on_branch(sha)]
        return matches[0] if len(matches) == 1 else None

    def changed_on_branch(self, sha):
        if sha not in self.branch_files:
            base = self.git("merge-base", "origin/main", sha, check=False)
            names = self.git("diff", "--name-only", base, sha, check=False) if base else ""
            self.branch_files[sha] = set(names.splitlines())
        return self.branch_files[sha]

    def touched_after(self, reviewed, final, path):
        main = ["--not", "origin/main"] if self.has_main else []
        commits = self.git("log", "--format=%H", "--cherry-pick", "--right-only", "--no-merges",
                           f"{reviewed}...{final}", *main, "--", path, check=False)
        return bool(commits)


def judge(repo, finding, head):
    sha = finding.run.sha
    resolved = [r for r in (repo.resolve(sha, p) for p in parse_paths(finding.location)) if r]
    if not resolved:
        return "unknown"
    return "changed" if any(repo.touched_after(sha, head, path) for path in resolved) else "unchanged"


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
    runs_dir = data / "output" / "code-review" / args.repo / "runs"
    repo = Repo(Path(args.repo_dir) if args.repo_dir else data / "sources" / args.repo, os.environ.get("GH", "gh"),
                args.objects_from)
    lenses, contexts = known_names(data)

    runs = [parse_run(p) for p in sorted(runs_dir.glob("*.md"))]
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
            paths = parse_paths(finding.location)
            key = (number, finding.lens, Path(paths[0]).name if paths else finding.location)
            if key in seen:
                continue
            seen.add(key)
            merged_prs.add(number)
            finding.pr = number
            finding.verdict = judge(repo, finding, head) if fetched else "unknown"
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
