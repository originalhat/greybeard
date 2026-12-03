#!/usr/bin/env python3
"""Print the recorded domain knowledge for a set of files.

Usage: domain-context.py <repo> [--sources <checkout>] [--ref <ref>] <file>...

Reads $GREYBEARD_DATA/output/knowledge-extraction/<repo>/ and prints, for the given
repo-relative files: the business rules whose Location names them (without their
evidence), the open questions whose Code location names them, the glossary terms used
in them, how many commits touched each file on <ref> since extraction, and where each
rule's anchored symbol lives now. Stdlib only.
"""
import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
from pathlib import Path

EXTENSIONS = "rb|rake|erb|haml|slim|js|jsx|ts|tsx|py|yml|yaml|json|sql|sh|css|scss|html|md|txt|csv"
BARE_FILES = "Gemfile|Gemfile\\.lock|Procfile|Dockerfile|Rakefile|Brewfile"
PATH_RE = re.compile(
    rf"^(/?[\w.*/-]+?\.(?:{EXTENSIONS})|/?(?:[\w.*-]+/)*(?:{BARE_FILES})|/?[\w.*-]+(?:/[\w.*-]+)*/)(?::.*)?$"
)
LINES_ONLY_RE = re.compile(r"^:L?\d")
SYMBOL_RE = re.compile(r"^(?:[A-Z][\w]*(?:::[A-Z][\w]*)*[#.])?[A-Za-z_][\w]*[?!=]?$")
BACKTICK_RE = re.compile(r"`([^`]+)`")
SECTION_RE = re.compile(r"^\*\*[^*]+:\*\*")


def normalize(path):
    path = re.sub(r"^.*?sources/[^/]+/", "", path)
    path = re.sub(r"^(\.\./|\./)+", "", path)
    return path.lstrip("/")


def location_refs(line):
    """Paths and anchored symbols named in a Location line, in order."""
    paths, symbols, last = [], [], None
    for m in BACKTICK_RE.finditer(line):
        token = m.group(1).strip()
        before, after = line[: m.start()].rstrip(), line[m.end():].lstrip()
        if LINES_ONLY_RE.match(token):
            continue
        pm = PATH_RE.match(token)
        if pm:
            last = normalize(pm.group(1))
            paths.append(last)
            continue
        in_parens = before.endswith("(") and after.startswith(")")
        if SYMBOL_RE.match(token) and ("#" in token or in_parens) and last:
            symbols.append((last, token))
    return paths, symbols


def matches(record_path, file):
    if not record_path:
        return False
    if record_path.endswith("/"):
        return file.startswith(record_path)
    if any(c in record_path for c in "*?["):
        return fnmatch.fnmatch(file, record_path) or fnmatch.fnmatch(file, "*/" + record_path)
    return file == record_path or file.endswith("/" + record_path)


def heading_level(line):
    m = re.match(r"^(#{1,6}) ", line)
    return len(m.group(1)) if m else 0


def blocks(text, header_re):
    """Yield (header match, block lines) for each heading matching header_re, up to the next heading at its level or above."""
    lines = text.splitlines()
    for i, line in enumerate(lines):
        m = header_re.match(line)
        if not m:
            continue
        level = heading_level(line)
        end = next((j for j in range(i + 1, len(lines)) if 0 < heading_level(lines[j]) <= level), len(lines))
        yield m, lines[i + 1:end]


def first_backtick(lines, label):
    for l in lines:
        if l.startswith(f"**{label}:**"):
            value = l.split(":**", 1)[1].split("·")[0].strip()
            m = BACKTICK_RE.search(value)
            return m.group(1) if m else value.strip("* ")
    return ""


def trim(lines):
    while lines and lines[-1].strip() in ("", "---"):
        lines.pop()
    while lines and not lines[0].strip():
        lines.pop(0)
    return lines


def without_evidence(lines):
    out, skipping = [], False
    for l in lines:
        if SECTION_RE.match(l):
            skipping = l.startswith("**Evidence:**")
        if not skipping:
            out.append(l)
    return trim(out)


def parse_rules(kb):
    rules = []
    for record in sorted((kb / "domains").glob("*.md")):
        for m, body in blocks(record.read_text(), re.compile(r"^### Rule:\s*(.+?)\s*$")):
            paths, symbols = [], []
            for l in body:
                if l.startswith("**Location:**"):
                    p, s = location_refs(l)
                    paths += p
                    symbols += s
            rules.append({
                "name": m.group(1),
                "record": record.name,
                "confidence": first_backtick(body, "Confidence"),
                "paths": paths,
                "symbols": symbols,
                "body": without_evidence(body),
            })
    return rules


def parse_questions(kb):
    path = kb / "open-questions.md"
    if not path.exists():
        return []
    questions = []
    for m, body in blocks(path.read_text(), re.compile(r"^#{3,4} (Q-[\w-]+):\s*(.+?)\s*$")):
        status = first_backtick(body, "Status")
        if re.match(r"(answered|wont)", status.lower()):
            continue
        paths = []
        for l in body:
            if l.startswith(("**Code location:**", "**Location:**")):
                paths += location_refs(l)[0]
        if not paths:
            for l in body:
                if not l.startswith("**Evidence"):
                    paths += location_refs(l)[0]
        questions.append({
            "id": m.group(1),
            "title": m.group(2),
            "priority": first_backtick(body, "Priority"),
            "status": status,
            "paths": paths,
            "question": question_text(body),
        })
    return questions


def question_text(body):
    question, inside = [], False
    for l in body:
        if l.startswith("#### "):
            inside = l.strip() == "#### The Question"
            continue
        if inside:
            question.append(l)
    if question:
        return trim(question)
    for l in body:
        if l.startswith("**Question:**"):
            return [l.split(":**", 1)[1].strip()]
    prose = []
    for l in body:
        if not l.strip():
            if prose:
                break
            continue
        if not l.startswith("**"):
            prose.append(l)
    return prose


def parse_terms(kb):
    path = kb / "ubiquitous-language.md"
    if not path.exists():
        return []
    terms = []
    for m, body in blocks(path.read_text(), re.compile(r"^### (.+?)\s*$")):
        definition, paths, in_used = "", [], False
        for i, l in enumerate(body):
            if l.startswith("**Definition:**"):
                definition = l.split(":**", 1)[1].strip()
                if not definition:
                    definition = next((x.strip() for x in body[i + 1:] if x.strip()), "")
            if SECTION_RE.match(l):
                in_used = l.startswith(("**Where Used:**", "**Used in:**"))
                continue
            if in_used:
                paths += [normalize(t) for t in BACKTICK_RE.findall(l) if PATH_RE.match(t)]
        terms.append({"name": m.group(1), "definition": definition, "paths": [p.split(":")[0] for p in paths]})
    return terms


def git(checkout, *args):
    result = subprocess.run(["git", "-C", str(checkout), *args], capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def symbol_line(source, name):
    name = re.split(r"[#.]", name)[-1]
    n = re.escape(name)
    end = r"(?![\w?!=])"
    pattern = re.compile(
        rf"^\s*(?:def\s+(?:self\.)?{n}{end}|{n}\s*=(?!=)|(?:export\s+)?(?:default\s+)?"
        rf"(?:const|let|var|function|class|module)\s+{n}{end}|(?:scope|enum|has_many|has_one|belongs_to)\s+:{n}{end})"
    )
    key = re.compile(rf"(?<![\w:]){n}:(?:\s|$)")
    mention = re.compile(rf"(?<![\w$]){n}{end}")
    lines = source.splitlines()
    for candidate in (pattern, key, mention):
        for number, line in enumerate(lines, 1):
            if candidate.search(line):
                return number
    return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("repo")
    parser.add_argument("files", nargs="+")
    parser.add_argument("--sources")
    parser.add_argument("--ref", default="origin/main")
    args = parser.parse_args()

    data = Path(os.environ.get("GREYBEARD_DATA") or Path.home() / ".greybeard-data")
    kb = data / "output" / "knowledge-extraction" / args.repo
    if not (kb / "domains").is_dir():
        print(f"No knowledge base for {args.repo} at {kb}.")
        return 0

    files = [normalize(f) for f in args.files]
    rules = [r for r in parse_rules(kb) if any(matches(p, f) for p in r["paths"] for f in files)]
    questions = [q for q in parse_questions(kb) if any(matches(p, f) for p in q["paths"] for f in files)]
    terms = [t for t in parse_terms(kb) if any(matches(p, f) for p in t["paths"] for f in files)]

    state = {}
    state_path = kb / ".extraction-state.json"
    if state_path.exists():
        state = json.loads(state_path.read_text())
    sha = state.get("last_extracted_sha", "")
    checkout = Path(args.sources) if args.sources else data / "sources" / args.repo
    has_checkout = git(checkout, "rev-parse", "--verify", "--quiet", args.ref) is not None

    print(f"# Domain context: {args.repo}")
    print(f"Extracted at {sha[:10] or 'unknown'} on {state.get('last_extracted_at', 'unknown')[:10]}.")
    if not has_checkout:
        print(f"No {args.ref} in {checkout}; commits since extraction and symbols not checked.")

    if has_checkout and sha:
        changed = []
        for f in files:
            log = git(checkout, "log", "--oneline", f"{sha}..{args.ref}", "--", f)
            count = len(log.splitlines()) if log else 0
            if count:
                changed.append(f"- {f}: {count} commit{'s' if count != 1 else ''} on {args.ref} since extraction")
        if changed:
            print("\n## Changed since extraction\n")
            print("\n".join(changed))

    if not (rules or questions or terms):
        print("\nNo recorded rules, questions or terms for these files.")
        return 0

    if rules:
        print("\n## Rules")
        for r in rules:
            print(f"\n### Rule: {r['name']} ({r['record']}, {r['confidence'] or 'unrated'})\n")
            print("\n".join(r["body"]))
            if not has_checkout:
                continue
            for anchor, symbol in r["symbols"]:
                targets = [anchor] if "/" in anchor and "*" not in anchor else [f for f in files if matches(anchor, f)]
                for target in targets:
                    source = git(checkout, "show", f"{args.ref}:{target}")
                    if source is None:
                        print(f"\nStale? {target} is not on {args.ref}.")
                        continue
                    line = symbol_line(source, symbol)
                    if line:
                        print(f"\nSymbol: `{symbol}` at {target}:{line} on {args.ref}")
                    else:
                        print(f"\nStale? `{symbol}` is not in {target} on {args.ref}.")

    if questions:
        print("\n## Open questions")
        for q in questions:
            print(f"\n### {q['id']}: {q['title']} ({q['priority'] or 'unrated'}, {q['status'] or 'open'})")
            if q["question"]:
                print("\n" + "\n".join(q["question"]))

    if terms:
        print("\n## Terms\n")
        for t in terms:
            print(f"- **{t['name']}**: {t['definition']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
