#!/usr/bin/env python3
"""Flag text that looks like PHI, without ever repeating it.

Usage: phi-lint.py [--patterns FILE] [PATH|-]...
Prints "<path>:<line>: <rule>" per hit. Exit 0 clean, 1 hits, 2 usage error.
Extra patterns, default $GREYBEARD_DATA/overlays/phi-patterns.txt, one per line:
"<rule-name><TAB><regex>" adds a rule, "allow<TAB><regex>" marks a safe span.
"""
import argparse
import os
import re
import sys
from pathlib import Path

MONTH = r"(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"
DATE = (
    r"(?:\b\d{4}-\d{1,2}-\d{1,2}\b"
    r"|\b\d{1,2}[/-]\d{1,2}[/-](?:\d{4}|\d{2})\b"
    rf"|\b{MONTH} \d{{1,2}},? \d{{4}}\b"
    rf"|\b\d{{1,2}} {MONTH},? \d{{4}}\b)"
)
BIRTH = r"(?<![a-z])(?:dob|d\.o\.b\.|date[ _]of[ _]birth|birth[ _-]?date|born)(?![a-z])"
NEAR = r"(?:(?!\):).){0,25}?"
UUID = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
RESERVED_DOMAIN = r"(?:[\w-]+\.)*(?:example\.(?:com|org|net)|[\w-]+\.(?:example|invalid))(?![\w.-])"
MIGRATION_TIMESTAMP = r"20\d\d(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])(?:[01]\d|2[0-3])[0-5]\d[0-5]\d(?!\d)"

GENERIC_RULES = [
    ("email", rf"(?<![\w.+-])(?!git@)[\w.+-]+@(?!{RESERVED_DOMAIN})(?:[a-z0-9-]+\.)+(?!(?:png|jpe?g|gif|svg|webp)\b)[a-z]{{2,}}"),
    ("phone", r"(?<![\w.-])(?:\+1[ .-]?)?(?:\(\d{3}\) ?|\d{3}[ .-])\d{3}[ .-]\d{4}(?![\w-])"),
    ("ssn", r"(?<![\w-])\d{3}-\d{2}-\d{4}(?![\w-])"),
    ("birth-date", rf"{BIRTH}{NEAR}{DATE}|{DATE}{NEAR}{BIRTH}"),
    ("uuid", rf"(?<![0-9a-f]){UUID}(?![0-9a-f])"),
    ("long-number", rf"(?<![\w$])(?<!\d\.)(?!{MIGRATION_TIMESTAMP})\d{{9,}}(?!\w|\.\d)"),
    ("record-url", rf"/(?:member|patient|individual|subscriber|dependent|claim|enrollment)s?/(?:{UUID}|[a-z]{{0,3}}\d+)(?![\w-])"),
]

# Shapes that look like identifiers but are not about a person.
GENERIC_SAFE = [
    r"(?i)\b(?:commits?|sha|pr)\s+`\d+`",
    r"`\d{7,12}`(?= \(#\d)",
    r"`\d{7,12}`(?=/`[0-9a-f]{7,12}`)",
    r"\b\d+\*",
    r"\b(\d)\1{8,}\b",
    r"(?<![\w-])(?:\+?1)?(?:\(555\) ?|555[ .-]?)\d{3}[ .-]?\d{4}(?![\w-])",
]


class UsageError(Exception):
    pass


def load_patterns(path):
    rules, allowed = [], []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        name, tab, regex = line.partition("\t")
        if not tab or not name or not regex:
            raise UsageError(f"{path}:{number}: expected <rule-name><TAB><regex>")
        try:
            pattern = re.compile(regex)
        except re.error:
            raise UsageError(f"{path}:{number}: invalid regex")
        if name == "allow":
            allowed.append(pattern)
        else:
            rules.append((name, pattern))
    return rules, allowed


def private_patterns(explicit):
    if explicit:
        return load_patterns(Path(explicit))
    data = Path(os.environ.get("GREYBEARD_DATA") or Path.home() / ".greybeard-data")
    default = data / "overlays" / "phi-patterns.txt"
    return load_patterns(default) if default.exists() else ([], [])


def read_lines(source):
    raw = sys.stdin.buffer.read() if source == "-" else Path(source).read_bytes()
    return raw.decode("utf-8", errors="replace").splitlines()


def hits(lines, rules, allowed):
    for number, line in enumerate(lines, 1):
        for pattern in allowed:
            line = pattern.sub(" ", line)
        for name, pattern in rules:
            if pattern.search(line):
                yield number, name


def main():
    parser = argparse.ArgumentParser(prog="phi-lint.py", description="Flag text that looks like PHI.")
    parser.add_argument("--patterns", help="private patterns file")
    parser.add_argument("paths", nargs="*", default=["-"], metavar="PATH")
    args = parser.parse_args()

    try:
        extra, allowed = private_patterns(args.patterns)
        rules = [(name, re.compile(regex, re.IGNORECASE)) for name, regex in GENERIC_RULES] + extra
        allowed = [re.compile(regex) for regex in GENERIC_SAFE] + allowed
        found = False
        for source in args.paths:
            for number, name in hits(read_lines(source), rules, allowed):
                found = True
                print(f"{source}:{number}: {name}")
    except (UsageError, OSError) as error:
        print(f"phi-lint: {error}", file=sys.stderr)
        return 2
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
