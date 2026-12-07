"""Reads code-review run records and the git history around them.

Shared by review-precision.py and open-findings.py. The record format is
workflows/code-review/templates/REVIEW-RUN-RECORD.md.
"""

import json
import os
import re
import subprocess
from dataclasses import dataclass, field
from pathlib import Path

PATH_RE = re.compile(r"[A-Za-z0-9_./\[\]-]*[A-Za-z0-9_\]-]\.[A-Za-z0-9]+")
PR_URL_RE = re.compile(r"https://github\.com/[^/\s]+/[^/\s]+/pull/(\d+)")
FIELD_RE = re.compile(r"^\*\*(?P<name>[^*]+):\*\*\s*(?P<value>.*)$")
PENDING_RE = re.compile(r"\bpending [a-z ]*?(check|decision)\b", re.IGNORECASE)


@dataclass
class Finding:
    number: str
    lens: str
    summary: str
    location: str
    outcome: str
    run: "Run"
    verdict: str = "unknown"
    final_commit: bool = False

    @property
    def kept(self):
        outcome = self.outcome.strip().lower()
        if outcome in ("kept", "promoted"):
            return True
        return outcome.startswith("kept (") and outcome != "kept (nit)"

    @property
    def nit(self):
        outcome = self.outcome.strip().lower()
        return outcome.startswith("demoted to nit") or outcome == "kept (nit)"

    @property
    def reported(self):
        """Numbered in the report; a PR-RISK verdict or a side note carries `–`."""
        return self.number[:1].isdigit()

    @property
    def dropped(self):
        return self.outcome.strip().lower().startswith("dropped")

    @property
    def key(self):
        paths = parse_paths(self.location)
        return (self.lens, Path(paths[0]).name if paths else self.location)


@dataclass
class Run:
    path: Path
    branch: str = ""
    pr_url: str = ""
    sha: str = ""
    mode: str = ""
    started: str = ""
    rows: list = field(default_factory=list)
    decisions: set = field(default_factory=set)
    posted: set = field(default_factory=set)
    user_dropped: set = field(default_factory=set)
    pending: dict = field(default_factory=dict)

    @property
    def date(self):
        match = re.match(r"(\d{4}-\d{2}-\d{2})", self.path.name)
        return match.group(1) if match else ""

    @property
    def order(self):
        """Same-day reruns are -2, -3, …; the first has no suffix."""
        base, suffix = re.match(r"^(.*?)(?:-(\d+))?$", self.path.stem).groups()
        return (self.date, self.started, base, int(suffix or 1))

    @property
    def findings(self):
        return [f for f in self.rows if f.kept]

    @property
    def user_drops(self):
        return len(self.user_dropped)


def parse_run(path):
    run = Run(path=path)
    columns = None
    section = ""
    for line in path.read_text(errors="replace").splitlines():
        if line.startswith("## "):
            section = line[3:].strip().lower()
            columns = None
            continue
        match = FIELD_RE.match(line)
        if match:
            name, value = match.group("name").strip(), match.group("value").strip()
            if name == "Branch":
                run.branch = value.strip("`").split(" ")[0].strip("`")
            elif name == "PR":
                url = PR_URL_RE.search(value)
                run.pr_url = url.group(0) if url else ""
            elif name == "HEAD SHA":
                sha = re.search(r"[0-9a-f]{7,40}", value)
                run.sha = sha.group(0) if sha else ""
            elif name == "Mode":
                run.mode = value.lower()
            elif name == "Run":
                run.started = value
            continue
        numbered = re.match(r"^\s*- #(\d+)\b:?\s*(.*)$", line)
        if numbered:
            number, rest = numbered.groups()
            if section.startswith("decisions"):
                run.decisions.add(number)
            elif section.startswith("interactive"):
                if rest.startswith("posted"):
                    run.posted.add(number)
                elif rest.startswith("dropped by user") or rest.startswith("reclassified"):
                    run.user_dropped.add(number)
            elif section.startswith("falsifiers"):
                pending = PENDING_RE.search(rest)
                if pending and "→" not in rest:
                    run.pending[number] = pending.group(1).lower()
            continue
        if not line.startswith("|"):
            columns = None if not line.strip() else columns
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        lowered = [cell.lower() for cell in cells]
        if "lens" in lowered and "outcome" in lowered:
            columns = {
                "number": 0,
                "lens": lowered.index("lens"),
                "summary": next((i for i, c in enumerate(lowered) if c.startswith("finding")), 2),
                "location": next((i for i, c in enumerate(lowered) if "file" in c or "location" in c), 3),
                "outcome": lowered.index("outcome"),
            }
            continue
        if columns is None or set(line.replace("|", "").strip()) <= set("-: "):
            continue
        if len(cells) <= max(columns.values()):
            continue
        run.rows.append(Finding(
            number=cells[columns["number"]],
            lens=cells[columns["lens"]],
            summary=cells[columns["summary"]],
            location=cells[columns["location"]].replace("`", ""),
            outcome=cells[columns["outcome"]],
            run=run,
        ))
    return run


def parse_paths(location):
    """'thing.rb:12-14, :30; other.rb' -> ['thing.rb', 'other.rb']"""
    paths = []
    for match in PATH_RE.finditer(location):
        if match.group(0) not in paths:
            paths.append(match.group(0))
    return paths


def runs_dir(repo):
    data = Path(os.environ.get("GREYBEARD_DATA", Path.home() / ".greybeard-data"))
    return data / "output" / "code-review" / repo / "runs"


def read_runs(repo):
    """Every run record for the repo, oldest first."""
    return sorted((parse_run(p) for p in runs_dir(repo).glob("*.md")), key=lambda run: run.order)


class Repo:
    def __init__(self, path, gh="gh", objects_from=()):
        self.path = path
        self.gh = gh
        self.env = dict(os.environ)
        alternates = [self.objects_dir(checkout) for checkout in objects_from]
        if alternates:
            self.env["GIT_ALTERNATE_OBJECT_DIRECTORIES"] = os.pathsep.join(alternates)
        self.trees = {}
        self.branch_files = {}
        self.fetched = set()
        self.prs = {}
        self.has_main = bool(self.git("rev-parse", "--verify", "-q", "origin/main", check=False))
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
            self.trees[sha] = self.git("ls-tree", "-r", "--name-only", sha, check=False).splitlines()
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

    def judge(self, finding, head):
        """'changed' if a commit after the review touched one of the finding's files."""
        sha = finding.run.sha
        resolved = [r for r in (self.resolve(sha, p) for p in parse_paths(finding.location)) if r]
        if not resolved:
            return "unknown"
        return "changed" if any(self.touched_after(sha, head, path) for path in resolved) else "unchanged"
