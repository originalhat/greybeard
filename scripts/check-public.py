#!/usr/bin/env python3
"""Block company and project specifics from public greybeard.

Patterns come from $GREYBEARD_DATA/overlays/public-denylist.txt (one Python
regex per line, # comments), so the list itself stays private.

  check-public.py              staged added lines (pre-commit)
  check-public.py --msg FILE   a commit message (commit-msg)
  check-public.py --all        every tracked file (audit)

Exits 1 on a match, 0 otherwise.
"""
import os
import re
import subprocess
import sys

DENYLIST = os.path.join(
    os.environ.get("GREYBEARD_DATA", os.path.expanduser("~/.greybeard-data")),
    "overlays",
    "public-denylist.txt",
)


def load_patterns():
    if not os.path.exists(DENYLIST):
        return None
    with open(DENYLIST) as f:
        lines = [line.rstrip("\n") for line in f]
    return [re.compile(line) for line in lines if line.strip() and not line.startswith("#")]


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


def staged_lines():
    path, line_no = None, 0
    for line in git("diff", "--cached", "-U0", "--no-color", "--no-ext-diff").splitlines():
        if line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None
        elif line.startswith("@@"):
            line_no = int(re.search(r"\+(\d+)", line).group(1))
        elif line.startswith("+") and path:
            yield path, line_no, line[1:]
            line_no += 1


def message_lines(path):
    with open(path) as f:
        for n, line in enumerate(f, 1):
            if not line.startswith("#"):
                yield "commit message", n, line.rstrip("\n")


def tracked_lines():
    for path in git("ls-files").splitlines():
        try:
            with open(path, encoding="utf-8") as f:
                for n, line in enumerate(f, 1):
                    yield path, n, line.rstrip("\n")
        except (UnicodeDecodeError, FileNotFoundError, IsADirectoryError):
            continue


def main(argv):
    patterns = load_patterns()
    if patterns is None:
        print(f"check-public: no denylist at {DENYLIST}; nothing checked", file=sys.stderr)
        return 0

    if argv[:1] == ["--msg"]:
        lines = message_lines(argv[1])
    elif argv[:1] == ["--all"]:
        lines = tracked_lines()
    else:
        lines = staged_lines()

    hits = [
        f"{path}:{n}: {m.group(0)!r}  {text.strip()[:120]}"
        for path, n, text in lines
        for pattern in patterns
        for m in [pattern.search(text)]
        if m
    ]
    if hits:
        print("check-public: company or project specifics in public greybeard:", file=sys.stderr)
        print("\n".join(hits), file=sys.stderr)
        print("Move them to $GREYBEARD_DATA (see CLAUDE.md, Public and private) or use a placeholder.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
