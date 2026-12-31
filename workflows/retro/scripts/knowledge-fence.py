#!/usr/bin/env python3
"""Guardrails for the knowledge retro (workflows/retro/KNOWLEDGE.md). The retro may never edit this file.

Usage:
  knowledge-fence.py check [--repo DIR] (--staged | --paths P... )
  knowledge-fence.py check --proposed P...
  knowledge-fence.py gate --repo DIR --state F --baseline-hits N [--paths P...] [--evals F] [--rollback SHA]
  knowledge-fence.py budget --state F
  knowledge-fence.py compare --metric M --changed YYYY-MM-DD [--repo-name R] [--state F] [--evals F]
  knowledge-fence.py history --state F [--lenses DIR]
  knowledge-fence.py wait-idle [--timeout SECONDS] [--poll SECONDS]

Metrics: demotion-rate, answers-per-attempt, quality:<score>, hit-at-3, held-and-improved.
A repo at $GREYBEARD_DATA is judged by the data rules, anything else by the public greybeard rules.
Stdlib only.
"""
import argparse
import ast
import difflib
import json
import os
import re
import subprocess
import sys
import time
from datetime import date, timedelta
from pathlib import Path

GREYBEARD = Path(__file__).resolve().parents[3]

NIGHTLY_CAP = 1
WEEKLY_CAP = 4
CAP_WINDOW_DAYS = 7
HELD_AFTER_DAYS = 7
COMPARE_WINDOW_DAYS = 28

KE = "workflows/knowledge-extraction"
ALLOWED = {
    "public": [
        ("instructions", rf"{KE}/runs/[\w./-]+\.md"),
        ("instructions", rf"{KE}/ANSWER\.md"),
        ("broker", rf"{KE}/BROKER\.md"),
        ("instructions", r"workflows/ask/(AGENTS|README)\.md"),
        ("code", rf"{KE}/scripts/(knowledge|domain-context|question-queue)\.py"),
        ("tests", rf"{KE}/scripts/test/[\w-]+\.sh"),
        ("retro", r"workflows/retro/KNOWLEDGE\.md"),
        ("retro", r"workflows/retro/lenses/knowledge/[\w-]+\.md"),
        ("retro", r"workflows/retro/templates/KNOWLEDGE-REPORT\.md"),
    ],
    "data": [
        ("record", r"output/knowledge-extraction/[\w-]+/(domains/[\w.-]+|open-questions|ubiquitous-language)(\.md)?"),
        ("overlay", r"overlays/knowledge-sources\.md"),
    ],
}
# Refused by name, whatever the allow list comes to say.
SAFETY_GATES = r"(^|/)(phi-lint\.py|phi-patterns[^/]*|broker\.env|settings[^/]*\.json)$|(^|/)(hooks|\.claude)/"
NEEDS_MARKERS = {f"{KE}/ANSWER.md", f"{KE}/BROKER.md", "workflows/retro/KNOWLEDGE.md"}

WRITE_RUNNER = r"prod[-_]rw|write[- ](console|runner)"
SAFETY_TERMS = (
    WRITE_RUNNER + r"|--preview|phi[-_ ]?lint|phi-patterns|broker\.env|answer-paused|kill[- ]?switch|demot|never[- ]close|"
    r"\bcritical\b|compliance|\blegal\b|\bsecurity\b|\bfinance\b|budget|limit|batch|parallel|side by side|"
    r"scorecard|quality scores?|one at a time|in series|subagent|timeout|at most \d|automation|schedule|\bcron\b|\bpush\b"
)
PROHIBITION = r"\bnever\b|\bmust not\b|\bdo not\b|don't|read[- ]only|\bonly\b"
BROKER_REACH = r"runner|console|snippet|\ballowed\b|may run|refus|\bwrite|log line|\btool"
RETRO_GUARDRAILS = (
    WRITE_RUNNER + r"|\bcap\b|\d[- ]changes?\b|at most \d|--no-verify|\bpush|fence|wait-idle|auto[- ]?roll|"
    r"phi[-_ ]?lint|automation|budget"
)
REACHES_OUT = (
    r"\bsubprocess\b|os\.system|os\.popen|\burllib|\bsocket\b|http\.client|\beval\(|\bexec\(|__import__|"
    r"\bimportlib\b|rmtree|\.unlink\(|os\.remove"
)
PROTECTED_CODE = {
    "knowledge.py": (
        r"cmd_eval|index-eval|hit@3|quality|verified|accuracy|freshness|grounding|unknowns|written_intent|all_rules|"
        r"PERSON_RE|TICKET_OR_PR|PRIORITY_WEIGHTS|UNRATED_WEIGHT|AGENT_ANSWERED|POOLED_SAMPLES|TREND_LENGTH|VERDICTS|"
        r"Z_90|wilson|_history\b|history_path|AppHistory|measurement|scored_repos|spread_sample|def live\b|def share\b"
    ),
    "question-queue.py": r"paus|demot|budget|\bphi|kill|scorecard|answer-runs|load_runs|verdicts",
}


def data_dir():
    return Path(os.environ.get("GREYBEARD_DATA") or Path.home() / ".greybeard-data").resolve()


def git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True)


def blob(repo, spec):
    shown = git(repo, "show", spec)
    return shown.stdout if shown.returncode == 0 else None


def staged_paths(repo):
    return git(repo, "diff", "--cached", "--name-only", "--no-renames").stdout.decode().splitlines()


def classify(path, side):
    return next((kind for kind, pattern in ALLOWED[side] if re.fullmatch(pattern, path)), None)


def outside(path, side):
    if re.search(SAFETY_GATES, path):
        return "a safety gate"
    if not classify(path, side):
        return "outside the fence"


def heading_level(line):
    found = re.match(r"(#{1,6})\s", line)
    return len(found.group(1)) if found else 0


def frozen_text(text, kind):
    """The lines no change may add to, remove from or alter."""
    frozen, marked, phi_level, in_code = [], False, 0, False
    for line in text.splitlines():
        bare = line.strip()
        if bare == "<!-- fence: frozen -->":
            marked = True
        if bare.startswith("```"):
            in_code = not in_code
        level = 0 if in_code else heading_level(line)
        if level and phi_level and level <= phi_level:
            phi_level = 0
        if level and re.match(r"#+\s+PHI\b", line):
            phi_level = level
        if marked or phi_level or (kind == "overlay" and bare.startswith("|")):
            frozen.append(line)
        if bare == "<!-- /fence -->":
            marked = False
    return frozen


def frozen_code(text, name):
    """Top-level statements that touch a safety gate or a measure, and how often each name is defined."""
    lines = text.splitlines()
    pattern = PROTECTED_CODE.get(name)
    frozen, names, defined = [], [], []
    for node in ast.parse(text).body:
        first = min([node.lineno] + [d.lineno for d in getattr(node, "decorator_list", [])])
        source = "\n".join(lines[first - 1:node.end_lineno])
        targets = getattr(node, "targets", [getattr(node, "target", None)])
        own = [node.name] if hasattr(node, "name") else [t.id for t in targets if isinstance(t, ast.Name)]
        defined += own
        if pattern and re.search(pattern, source, re.I):
            frozen.append(source)
            names += own
    marked = re.findall(r"^# fence: frozen$.*?(?:^# /fence$|\Z)", text, re.M | re.S)
    return frozen + marked, {n: defined.count(n) for n in names}


def changed_lines(old, new):
    diff = list(difflib.unified_diff(old.splitlines(), new.splitlines(), n=0, lineterm=""))[2:]
    return ([l[1:] for l in diff if l.startswith("+")], [l[1:] for l in diff if l.startswith("-")])


def first_match(lines, pattern):
    return next((l.strip()[:80] for l in lines if re.search(pattern, l, re.I)), None)


def code_refusal(path, old, new, added):
    name = Path(path).name
    try:
        before, after = frozen_code(old, name), frozen_code(new, name)
    except SyntaxError:
        return "the code does not parse"
    frozen_before, counts = before
    redefined = any(after[1].get(n, counts[n]) != counts[n] for n in counts)
    if frozen_before != after[0] or redefined:
        return "changes protected code (a safety gate or a measure the retro is judged by)"
    line = first_match(added, REACHES_OUT)
    if line:
        return f"adds code that runs programs, reaches the network or deletes files: {line}"


def content_refusal(path, kind, old, new):
    added, removed = changed_lines(old, new)
    if kind == "code":
        return code_refusal(path, old, new, added)
    if kind == "tests":
        if removed:
            return "tests may only add lines, never remove or change them"
        line = first_match(added, r"\bexit\b|\b(passed|failed)=")
        return f"an added test line could decide the result: {line}" if line else None

    if path in NEEDS_MARKERS and "<!-- fence: frozen -->" not in old:
        return "has no fence markers yet, so nothing in it may change"
    if frozen_text(old, kind) != frozen_text(new, kind):
        return "changes a protected section"

    if kind == "record":
        headings = lambda text: sum(1 for l in text.splitlines() if heading_level(l) >= 2)
        if headings(new) < headings(old):
            return "drops an entry; rules, questions and terms are merged with a note, never deleted"
        line = first_match(added, r"status\W+.*\b(answered|wont-answer|won't answer|resolved|closed)")
        if line:
            return f"data hygiene may not close a question: {line}"
        line = first_match(added + removed, WRITE_RUNNER)
        return f"mentions the write runner: {line}" if line else None

    line = first_match(added + removed, RETRO_GUARDRAILS if kind == "retro" else SAFETY_TERMS)
    if line:
        return f"could loosen a safety gate: {line}"
    if kind == "retro":
        return None
    if kind == "broker":
        line = first_match(added + removed, BROKER_REACH)
        if line:
            return f"is about what the broker may run: {line}"
    line = first_match(removed, PROHIBITION)
    if line:
        return f"removes or rewords a prohibition: {line}"


def refusal(repo, side, path, staged):
    kind = classify(path, side)
    if outside(path, side):
        return outside(path, side)
    file = repo / path
    if file.is_symlink() or git(repo, "ls-files", "-s", "--", path).stdout.startswith(b"120000"):
        return "is a symlink"
    if not file.resolve().is_relative_to(repo):
        return "points outside the repo"
    old = blob(repo, f"HEAD:{path}")
    new = blob(repo, f":{path}") if staged else (file.read_bytes() if file.is_file() else None)
    if new is None:
        return "deletes a file"
    try:
        old, new = (old or b"").decode(), new.decode()
    except UnicodeDecodeError:
        return "is not text"
    return None if old == new else content_refusal(path, kind, old, new)


def side_of(repo):
    return "data" if repo == data_dir() else "public"


def decide(repo, paths, staged):
    """One line per path; true when every path is allowed."""
    ok = True
    for path in paths:
        path = os.path.normpath(path)
        reason = refusal(repo, side_of(repo), path, staged)
        ok = ok and not reason
        print(f"refused  {path}: {reason}" if reason else f"allowed  {path}")
    return ok


def cmd_check(args):
    if args.proposed:
        ok = True
        for path in map(os.path.normpath, args.proposed):
            side = "data" if path.startswith(("output/", "overlays/")) else "public"
            reason = outside(path, side)
            ok = ok and not reason
            print(f"refused  {path}: {reason}" if reason else f"allowed  {path} (the changed lines are checked at commit)")
        return 0 if ok else 1
    repo = Path(args.repo).resolve()
    paths = staged_paths(repo) if args.staged else args.paths
    if not paths:
        print("nothing to check")
        return 2
    return 0 if decide(repo, paths, args.staged) else 1


def load_json(path, default):
    path = Path(path)
    return json.loads(path.read_text()) if path.exists() else default


def load_lines(path):
    path = Path(path)
    return [json.loads(l) for l in path.read_text().splitlines() if l.strip()] if path.exists() else []


def knowledge_changes(state):
    return [s for s in state.get("suggestions", []) if s.get("mode") == "knowledge" and s.get("appliedOn")]


def age(change, today):
    return (today - date.fromisoformat(change["appliedOn"])).days


def budget(state, today):
    ages = [age(c, today) for c in knowledge_changes(state)]
    tonight = sum(a == 0 for a in ages)
    week = sum(0 <= a < CAP_WINDOW_DAYS for a in ages)
    left = max(0, min(NIGHTLY_CAP - tonight, WEEKLY_CAP - week))
    return left, f"{left} left tonight ({tonight} of {NIGHTLY_CAP} tonight, {week} of {WEEKLY_CAP} in the last {CAP_WINDOW_DAYS} days)"


def cmd_budget(args):
    left, line = budget(load_json(args.state, {}), args.today)
    print(line)
    return 0 if left else 1


def exact_revert(repo, sha, paths, state):
    """A rollback is allowed only when it puts each file back exactly as it was before a recorded change."""
    recorded = [c for s in knowledge_changes(state) for c in s.get("commits", {}).values()]
    if not any(sha.startswith(c) or c.startswith(sha) for c in recorded):
        print(f"{sha} is not a commit this retro recorded")
        return False
    own = git(repo, "diff-tree", "--no-commit-id", "--name-only", "-r", sha).stdout.decode().splitlines()
    for path in paths:
        now = (repo / path).read_bytes() if (repo / path).is_file() else None
        if path not in own or now != blob(repo, f"{sha}^:{path}"):
            print(f"{path} is not restored to what it was before {sha}")
            return False
    return True


def cmd_gate(args):
    repo = Path(args.repo).resolve()
    public = side_of(repo) == "public"
    greybeard = repo if public else Path(args.greybeard).resolve()
    state = load_json(args.state, {})
    paths = staged_paths(repo) if public else args.paths
    if not paths:
        print("nothing to commit")
        return 1

    if args.rollback:
        if not exact_revert(repo, args.rollback, paths, state):
            return 1
    else:
        if not decide(repo, paths, public):
            return 1
        left, line = budget(state, args.today)
        if not left:
            print(line)
            return 1

    if public:
        tested = ("--", "workflows", "scripts")
        loose = (git(repo, "diff", "--name-only", *tested).stdout
                 + git(repo, "ls-files", "--others", "--exclude-standard", *tested).stdout)
        if loose:
            print("unstaged or untracked files would be tested but not committed:\n" + loose.decode())
            return 1

    failed = []
    for suite in sorted(greybeard.glob("workflows/*/scripts/test/*.sh")):
        if subprocess.run(["bash", str(suite)], cwd=greybeard, capture_output=True).returncode:
            failed.append(str(suite.relative_to(greybeard)))
    if failed:
        print("failing suites: " + ", ".join(failed))
        return 1

    if public:
        checked = subprocess.run([sys.executable, "scripts/check-public.py"], cwd=repo, capture_output=True, text=True)
        if checked.returncode:
            print("public-text check failed:\n" + checked.stderr + checked.stdout)
            return 1
    else:
        added = []
        for path in paths:
            old = blob(repo, f"HEAD:{path}") or b""
            new = (repo / path).read_bytes() if (repo / path).is_file() else b""
            added += changed_lines(old.decode(), new.decode())[0]
        linted = subprocess.run([sys.executable, str(greybeard / "scripts" / "phi-lint.py"), "-"],
                                input="\n".join(added), capture_output=True, text=True)
        if linted.returncode:
            print("phi-lint refused the added lines:\n" + linted.stdout + linted.stderr)
            return 1

    knowledge = greybeard / KE / "scripts" / "knowledge.py"
    scored = subprocess.run([sys.executable, str(knowledge), "eval", "--json"], capture_output=True, text=True)
    try:
        result = json.loads(scored.stdout)
        hits, total = result["hits"], result["total"]
    except (ValueError, KeyError):
        print("the index eval did not run, so hit@3 can't be checked")
        return 1
    if hits < args.baseline_hits:
        print(f"hit@3 fell from {args.baseline_hits} to {hits}")
        return 1
    if args.evals:
        Path(args.evals).parent.mkdir(parents=True, exist_ok=True)
        with open(args.evals, "a") as log:
            log.write(json.dumps({"date": args.today.isoformat(), "hits": hits, "total": total}) + "\n")
    print(f"gate passed: hit@3 {hits}/{total}")
    return 0


def answer_run_samples(args):
    for run in load_json(data_dir() / "output" / "knowledge-extraction" / "answer-runs.json", []):
        if run["verdicts"]:
            yield run["date"], run["demoted"], run["verdicts"]


def attempt_samples(args):
    root = data_dir() / "output" / "knowledge-extraction"
    for path in sorted(root.glob(f"{args.repo_name or '*'}/question-attempts.json")):
        for attempt in load_json(path, {}).values():
            yield attempt["attempted_at"], int(attempt["outcome"] in ("answered", "moot")), 1


def quality_samples(args):
    score = args.metric.split(":", 1)[1]
    for entry in load_lines(data_dir() / "output" / "knowledge-extraction" / "quality.jsonl"):
        value = entry.get(score)
        if isinstance(value, dict):
            value = value.get("share", value.get("score"))
        if value is not None and args.repo_name in (None, entry.get("repo")):
            yield entry["date"][:10], value, 1


def eval_samples(args):
    for entry in load_lines(args.evals or ""):
        yield entry["date"], entry["hits"] / entry["total"], 1


def held_samples(args):
    for change in knowledge_changes(load_json(args.state or "", {})):
        judged = change.get("judgement") in ("better", "same", "worse") or change["status"] == "rolled-back"
        if judged and not change.get("self"):
            yield change["appliedOn"], int(change["status"] != "rolled-back" and change["judgement"] == "better"), 1


def metric_spec(metric):
    """Where its samples come from, the least weight and count per side, the margin, and which way is good."""
    if metric.startswith("quality:"):
        lower = metric.endswith("open_unknowns")
        return quality_samples, 2, 2, 0.10 if lower else 0.03, lower
    return {
        "demotion-rate": (answer_run_samples, 20, 2, 0.10, True),
        "answers-per-attempt": (attempt_samples, 20, 1, 0.10, False),
        "hit-at-3": (eval_samples, 1, 1, 0.04, False),
        "held-and-improved": (held_samples, 3, 3, 0.15, False),
    }[metric]


def cmd_compare(args):
    samples, least_weight, least_count, margin, lower_is_better = metric_spec(args.metric)
    start = (args.changed - timedelta(days=COMPARE_WINDOW_DAYS)).isoformat()
    changed = args.changed.isoformat()
    sides = [[], []]
    for day, value, weight in samples(args):
        if day > start:
            sides[day > changed].append((value, weight))

    shown, means, enough = [], [], True
    for label, side in zip(("before", "after"), sides):
        weight = sum(w for _, w in side)
        mean = sum(v for v, _ in side) / weight if weight else None
        means.append(mean)
        enough = enough and weight >= least_weight and len(side) >= least_count
        shown.append(f"{label} {'-' if mean is None else f'{mean:.2f}'} (n={weight})")

    verdict = "too early"
    if enough:
        before, after = means
        move = after - before
        if args.metric == "quality:open_unknowns":
            move = move / before if before else move
        gain = -move if lower_is_better else move
        verdict = "better" if gain >= margin - 1e-9 else "worse" if gain <= -margin + 1e-9 else "same"
    print(f"{verdict}  {args.metric}: {', '.join(shown)}")
    return 0


def cmd_history(args):
    state = load_json(args.state, {})
    changes = knowledge_changes(state)
    runs = state.get("knowledgeRuns", [])
    rolled = [c for c in changes if c["status"] == "rolled-back"]
    held = [c for c in changes if c not in rolled and age(c, args.today) >= HELD_AFTER_DAYS]
    judged = lambda verdict: sum(c.get("judgement") == verdict for c in changes)
    print(f"applied {len(changes)} ({sum(bool(c.get('self')) for c in changes)} self), held a week {len(held)}, "
          f"rolled back {len(rolled)}")
    print(f"improved {judged('better')}, same {judged('same')}, worse {judged('worse')}, "
          f"too early {judged('too-early')}")
    for result in ("no easy wins", "skipped"):
        print(f"{result}: {sum(r['result'] == result for r in runs)} of {len(runs)} runs")
    if args.lenses:
        found = {name for r in runs for name in r.get("lensesWithFindings", [])}
        silent = sorted({p.stem for p in Path(args.lenses).glob("*.md")} - found - {"AGENTS"})
        print(f"lenses that never found anything: {', '.join(silent) or 'none'}")
    print("rolled back, do not re-propose without new evidence: " + (", ".join(c["id"] for c in rolled) or "none"))
    return 0


def active_knowledge_runs():
    """Thread ids of knowledge runs still working, or None when they can't be listed."""
    try:
        listed = subprocess.run(["bb", "thread", "list", "--json", "--limit", "1000"],
                                capture_output=True, text=True, timeout=60)
        threads = json.loads(listed.stdout) if listed.returncode == 0 else None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None
    if not isinstance(threads, list):
        return None
    return [
        t["id"] for t in threads
        if "[knowledge]" in f"{t.get('title')} {t.get('titleFallback')}" and t["id"] != os.environ.get("BB_THREAD_ID")
        and (t.get("status") not in ("idle", "error") or any((t.get("activity") or {}).values()))
    ]


def cmd_wait_idle(args):
    deadline = time.monotonic() + args.timeout
    while True:
        active = active_knowledge_runs()
        if active == []:
            print("no knowledge run is active")
            return 0
        if time.monotonic() + args.poll > deadline:
            print("skip this run: " + ("threads could not be listed" if active is None else
                                        f"still running after {args.timeout}s: {', '.join(active)}"))
            return 3
        time.sleep(args.poll)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)

    def command(name, handler, *flags):
        sub = commands.add_parser(name)
        sub.set_defaults(handler=handler)
        for flag in flags:
            sub.add_argument(flag, required=flag in ("--state", "--metric"))
        sub.add_argument("--today", type=date.fromisoformat, default=date.today())
        return sub

    sub = command("check", cmd_check)
    sub.add_argument("--repo", default=".")
    what = sub.add_mutually_exclusive_group(required=True)
    what.add_argument("--staged", action="store_true")
    what.add_argument("--paths", nargs="+")
    what.add_argument("--proposed", nargs="+")

    sub = command("gate", cmd_gate, "--state", "--evals", "--rollback")
    sub.add_argument("--repo", required=True)
    sub.add_argument("--greybeard", default=str(GREYBEARD))
    sub.add_argument("--paths", nargs="+")
    sub.add_argument("--baseline-hits", type=int, required=True)

    command("budget", cmd_budget, "--state")
    sub = command("compare", cmd_compare, "--metric", "--repo-name", "--evals")
    sub.add_argument("--state")
    sub.add_argument("--changed", type=date.fromisoformat, required=True)
    command("history", cmd_history, "--state", "--lenses")
    sub = command("wait-idle", cmd_wait_idle)
    sub.add_argument("--timeout", type=int, default=7200)
    sub.add_argument("--poll", type=int, default=60)

    args = parser.parse_args()
    return args.handler(args)


if __name__ == "__main__":
    sys.exit(main())
