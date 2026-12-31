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
# Includes file-router segments: (group)/ and [param].
SEGMENT = r"(?:[\w.*+-]|\[[\w.]+\]|\([\w-]+\)(?=/))+"
PATH_RE = re.compile(
    rf"^(/?(?:{SEGMENT}/)*?{SEGMENT}?\.(?:{EXTENSIONS})|/?(?:{SEGMENT}/)*(?:{BARE_FILES})|/?(?:{SEGMENT}/)+)(?::.*)?$"
)
LINES_ONLY_RE = re.compile(r"^:L?\d")
SYMBOL_RE = re.compile(r"^(?:[A-Z][\w]*(?:::[A-Z][\w]*)*[#.])?[A-Za-z_][\w]*[?!=]?$")
BACKTICK_RE = re.compile(r"`([^`]+)`")
SECTION_RE = re.compile(r"^\*\*[^*]+:\*\*")
RULE_RE = re.compile(r"^### Rule:\s*(.+?)\s*$")
QUESTION_RE = re.compile(r"^#{2,4} (?:Open Question: )?\[?(Q-[\w-]+)\]?:\s*(.+?)\s*$")
TERM_RE = re.compile(r"^### (.+?)\s*$")
CLOSED_RE = re.compile(r"answered|resolved|wont|moot")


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
    if file == record_path:
        return True
    if record_path.endswith("/"):
        return file.startswith(record_path)
    if any(c in record_path for c in "*?["):
        return fnmatch.fnmatch(file, record_path) or fnmatch.fnmatch(file, "*/" + record_path)
    return file == record_path or file.endswith("/" + record_path)


def heading_levels(lines):
    """The heading level of each line, 0 for text. A # inside a closed code fence is text."""
    levels, fenced, opened = [], False, 0
    for i, line in enumerate(lines):
        if line.lstrip().startswith("```"):
            fenced, opened = not fenced, i
        m = None if fenced else re.match(r"^(#{1,6}) ", line)
        levels.append(len(m.group(1)) if m else 0)
    if fenced:
        levels[opened + 1:] = heading_levels(lines[opened + 1:])
    return levels


def numbered_blocks(text, header_re):
    """Yield (line number, header match, block lines) for each heading matching header_re, up to the next heading at its level or above."""
    lines = text.splitlines()
    levels = heading_levels(lines)
    for i, line in enumerate(lines):
        m = header_re.match(line) if levels[i] else None
        if not m:
            continue
        end = next((j for j in range(i + 1, len(lines)) if 0 < levels[j] <= levels[i]), len(lines))
        yield i + 1, m, lines[i + 1:end]


def field(lines, *labels):
    for label in labels:
        for l in lines:
            m = re.search(rf"\*\*{label}:\*\*\s*([^·]*)", l)
            if m:
                return m.group(1).replace("*", "").replace("`", "").split(" — ")[0].strip()
    return ""


def first_backtick(lines, label):
    for l in lines:
        if l.startswith(f"**{label}:**"):
            value = l.split(":**", 1)[1].split("·")[0].strip()
            m = BACKTICK_RE.search(value)
            return m.group(1) if m else value.strip("* ")
    return ""


def trim(lines):
    lines = list(lines)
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
        for line, m, body in numbered_blocks(record.read_text(), RULE_RE):
            paths, symbols = [], []
            for l in body:
                if l.startswith("**Location:**"):
                    p, s = location_refs(l)
                    paths += p
                    symbols += s
            rules.append({
                "name": m.group(1),
                "record": record.name,
                "line": line,
                "confidence": first_backtick(body, "Confidence"),
                "paths": paths,
                "symbols": symbols,
                "body": without_evidence(body),
                "full": trim(body),
            })
    return rules


def answered_section_lines(text):
    """The line numbers that sit under an "Answered Questions" heading."""
    lines = text.splitlines()
    inside, numbers = False, set()
    for number, (line, level) in enumerate(zip(lines, heading_levels(lines)), 1):
        if level in (1, 2):
            inside = "answered questions" in line.lower()
        if inside:
            numbers.add(number)
    return numbers


def parse_questions(kb, include_closed=False):
    path = kb / "open-questions.md"
    if not path.exists():
        return []
    text = path.read_text()
    answered = answered_section_lines(text)
    questions = []
    for line, m, body in numbered_blocks(text, QUESTION_RE):
        status = field(body, "Status")
        if not status and line in answered:
            status = "answered"
        if not include_closed and CLOSED_RE.match(status.lower()):
            continue
        paths = []
        for l in body:
            if l.startswith(("**Code location:**", "**Location:**")):
                paths += location_refs(l)[0]
        if not paths:
            for l in body:
                if not l.startswith("**Evid"):
                    paths += location_refs(l)[0]
        questions.append({
            "id": m.group(1),
            "title": m.group(2),
            "line": line,
            "priority": field(body, "Priority"),
            "status": status,
            "domain": field(body, "Domain"),
            "audience": field(body, "Audience"),
            "paths": paths,
            "question": question_text(body),
            "full": trim(body),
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
    for line, m, body in numbered_blocks(path.read_text(), TERM_RE):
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
        terms.append({
            "name": m.group(1),
            "line": line,
            "definition": definition,
            "paths": [p.split(":")[0] for p in paths],
            "full": trim(body),
        })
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


def extraction_state(kb):
    path = kb / ".extraction-state.json"
    return json.loads(path.read_text()) if path.exists() else {}


def has_ref(checkout, ref):
    return git(checkout, "rev-parse", "--verify", "--quiet", ref) is not None


def changed_since(checkout, sha, ref, files):
    changed = []
    for f in files:
        log = git(checkout, "log", "--oneline", f"{sha}..{ref}", "--", f)
        count = len(log.splitlines()) if log else 0
        if count:
            changed.append(f"- {f}: {count} commit{'s' if count != 1 else ''} on {ref} since extraction")
    return changed


def symbol_notes(symbols, files, checkout, ref):
    """Where each anchored symbol is on ref now, or that it's gone."""
    notes = []
    for anchor, symbol in symbols:
        targets = [anchor] if "/" in anchor and "*" not in anchor else [f for f in files if matches(anchor, f)]
        for target in targets:
            source = git(checkout, "show", f"{ref}:{target}")
            if source is None:
                notes.append(f"Stale? {target} is not on {ref}.")
                continue
            line = symbol_line(source, symbol)
            if line:
                notes.append(f"Symbol: `{symbol}` at {target}:{line} on {ref}")
            else:
                notes.append(f"Stale? `{symbol}` is not in {target} on {ref}.")
    return notes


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

    state = extraction_state(kb)
    sha = state.get("last_extracted_sha", "")
    checkout = Path(args.sources) if args.sources else data / "sources" / args.repo
    has_checkout = has_ref(checkout, args.ref)

    print(f"# Domain context: {args.repo}")
    print(f"Extracted at {sha[:10] or 'unknown'} on {state.get('last_extracted_at', 'unknown')[:10]}.")
    if not has_checkout:
        print(f"No {args.ref} in {checkout}; commits since extraction and symbols not checked.")

    if has_checkout and sha:
        changed = changed_since(checkout, sha, args.ref, files)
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
            if has_checkout:
                for note in symbol_notes(r["symbols"], files, checkout, args.ref):
                    print(f"\n{note}")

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
