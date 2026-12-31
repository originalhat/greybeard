#!/usr/bin/env python3
"""Search the recorded domain knowledge through a generated index.

Usage:
  knowledge.py search "<text>" [--repo r] [--kind k] [--status s] [--limit 10]
  knowledge.py get <id>
  knowledge.py file <repo> <path>... [--sources <checkout>] [--ref origin/main]
  knowledge.py term <word>
  knowledge.py questions [--repo r] [--domain d] [--audience a] [--status s]
  knowledge.py stats
  knowledge.py build
  knowledge.py eval
  knowledge.py quality [--repo r] [--record]
  knowledge.py quality sample <repo> --seed <s> [--n 20]
  knowledge.py quality verified <repo> --holds n --partly n --wrong n --gone n [--rules id,...] [--seed s]

quality scores how far to trust each repo's records. Grounding is the live rules backed by written
intent, freshness the anchored rules whose code at origin/main hasn't moved since extraction or
verification, open unknowns the priority-weighted open questions per 100 rules (lower is better),
accuracy the share found true in the last 3 verified samples, and trusted accuracy times freshness.
History is appended to output/knowledge-extraction/quality.jsonl. In `quality verified`, --rules names
the rules found to still hold; freshness counts those as verified from that commit.

Every command takes --json. A hit line is: id, kind, status or confidence, path:line, title,
tab separated, with paths relative to $GREYBEARD_DATA. The markdown records stay the source
of truth; the index at $GREYBEARD_DATA/index/knowledge.sqlite is rebuilt whenever the data
repo's HEAD, a source file or the schema has changed. Stdlib only.
"""
import argparse
import hashlib
import importlib.util
import json
import math
import os
import random
import re
import sqlite3
import subprocess
import sys
import tempfile
from collections import Counter
from datetime import date
from pathlib import Path

SCHEMA_VERSION = 2
KINDS = ["rule", "question", "term", "section", "runbook"]
RETIRED_RE = re.compile(r"\((removed|superseded|retired|deprecated)\b", re.I)
RETIRED_WEIGHT = 0.5
STATEMENT_WEIGHT = 2
COLUMN_WEIGHTS = "5.0, 3.0, 1.0, 1.0"
STATEMENT_LABELS = ("The rule", "Why", "The Question", "The question", "Question", "Definition", "Symptom",
                    "What we don't know")
SAME_MEANING = [
    ("sign out", "log out", "logged out", "logout", "signout"),
    ("sign in", "log in", "login", "signin"),
    ("identifier", "id", "uuid", "key"),
    ("delete", "remove", "destroy"),
    ("human", "manual", "manually"),
    ("unique", "duplicate", "share"),
]
SECTION_KEYWORDS = {"boundaries": "reads from writes to affects triggered by depends on integrates pulls data"}
SKIPPED_SECTIONS = ("change log", "open questions")
MUST_INDEX_RE = re.compile(r"^#{1,6}\s+(?:Rule:|(?:~~|Open Question:\s*)?\[?Q-[A-Z0-9-]*\d)")
COLUMNS = ["id", "kind", "repo", "domain", "title", "status", "priority", "confidence",
           "audience", "path", "line", "anchors", "sources", "body", "keywords"]
STOPWORDS = set("""a an and are as at be but by can could did do does for from get gets had has have how i
if in into is it its may me my no not of on or our should so than that the their them then there these they
this to us was we were what when where which who why will with would you your""".split())
PERSON_RE = re.compile(
    r"(?<!not )(?<!not yet )(?:\bSME(?=\s*(?:confirmed|-confirmed|statement|decision|on PR|[:,(]))"
    r"|(?<=\()SME\b|\+ SME\b)")
TICKET_OR_PR_RE = re.compile(
    r"(?<![\w-])(?!(?:ICD|UTF|SHA|ISO|RFC)-)[A-Z]{2,}-[1-9]\d+\b"
    r"|(?<![\w&])#\d{2,}\b|\bPRs? #?\d+|\bPR (?:body|description)")
PROVENANCE_RE = re.compile(r"^(?:> )?\**(?:Confidence|Source)\b")
PRIORITY_WEIGHTS = {"critical": 4, "high": 2, "medium": 1, "low": 0.5}
UNRATED_WEIGHT = 1
AGENT_ANSWERED = "answered (agent, unreviewed)"
POOLED_SAMPLES = 3
Z_90 = 1.6449
TREND_LENGTH = 6
VERDICTS = ("holds", "partly", "wrong", "gone")
TRENDS = {
    "grounding": ("grounding", "share"), "person-confirmed": ("person_confirmed", "share"),
    "freshness": ("freshness", "share"), "open unknowns": ("open_unknowns", "score"),
    "accuracy": ("accuracy", "share"), "trusted": ("trusted_share",),
}


def load_domain_context():
    spec = importlib.util.spec_from_file_location("domain_context", Path(__file__).with_name("domain-context.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


records = load_domain_context()


def data_dir():
    return Path(os.environ.get("GREYBEARD_DATA") or Path.home() / ".greybeard-data")


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def domain_slug(name):
    return slug(name.split("/")[0])


def repo_dirs(data):
    root = data / "output" / "knowledge-extraction"
    return sorted(p for p in root.iterdir() if p.is_dir()) if root.is_dir() else []


def runbook_root(data):
    return data / "output" / "on-call" / "runbooks"


def source_files(data):
    files = []
    for kb in repo_dirs(data):
        files += sorted((kb / "domains").glob("*.md"))
        files += [p for p in (kb / "open-questions.md", kb / "ubiquitous-language.md") if p.exists()]
    return files + sorted(runbook_root(data).rglob("*.md"))


def fingerprint(data):
    head = subprocess.run(["git", "-C", str(data), "rev-parse", "HEAD"], capture_output=True, text=True)
    digest = hashlib.sha1(f"{SCHEMA_VERSION} {head.stdout.strip()}".encode())
    for path in source_files(data):
        stat = path.stat()
        digest.update(f"{path} {stat.st_mtime_ns} {stat.st_size}\n".encode())
    return digest.hexdigest()


def row(data, path, kind, repo, ident, title, body, line=1, **extra):
    return {
        **dict.fromkeys(COLUMNS, ""),
        "id": f"{repo}/{ident}", "kind": kind, "repo": repo, "title": title, "body": "\n".join(body),
        "path": path.relative_to(data).as_posix(), "line": line, **extra,
    }


def labelled_block(body, *labels):
    out, inside = [], False
    for l in body:
        if records.SECTION_RE.match(l) or l.startswith("#"):
            inside = l.lstrip("# ").strip("*").startswith(labels)
        if inside:
            out.append(l)
    return "\n".join(out)


def rule_rows(data, kb):
    for r in records.parse_rules(kb):
        path = kb / "domains" / r["record"]
        retired = RETIRED_RE.search(r["name"])
        anchors = list(dict.fromkeys(r["paths"])) + [f"{p}#{s}" for p, s in r["symbols"]]
        name = r["name"].split(" (")[0]
        yield row(data, path, "rule", kb.name, f"{path.stem}/rule/{slug(name)}", r["name"], r["full"], r["line"],
                  domain=path.stem, confidence=r["confidence"], anchors="\n".join(anchors),
                  status=retired.group(1).lower() if retired else "current",
                  sources=labelled_block(r["full"], "Evidence"))


def question_rows(data, kb):
    path = kb / "open-questions.md"
    for q in records.parse_questions(kb, include_closed=True):
        yield row(data, path, "question", kb.name, q["id"], q["title"], q["full"], q["line"],
                  domain=domain_slug(q["domain"]), status=q["status"], priority=q["priority"],
                  audience=q["audience"], anchors="\n".join(dict.fromkeys(q["paths"])),
                  sources=labelled_block(q["full"], "Evidence"))


def term_rows(data, kb):
    path = kb / "ubiquitous-language.md"
    for t in records.parse_terms(kb):
        yield row(data, path, "term", kb.name, f"term/{slug(t['name'])}", t["name"], t["full"], t["line"],
                  anchors="\n".join(dict.fromkeys(t["paths"])))


def section_rows(data, repo, path, domain):
    """The prose and tables under each # or ## heading that no rule or term entry already holds."""
    lines = path.read_text().splitlines()
    levels = records.heading_levels(lines)
    starts = [i for i, level in enumerate(levels) if level in (1, 2)]
    for start, end in zip(starts, starts[1:] + [len(lines)]):
        title = lines[start].lstrip("# ").strip()
        if title.lower().startswith(("domain:", "ubiquitous language") + SKIPPED_SECTIONS):
            continue
        body, skip_level = [], 0
        for i in range(start + 1, end):
            if levels[i] and levels[i] <= (skip_level or 6):
                entry = records.RULE_RE.match(lines[i]) or (domain == "glossary" and records.TERM_RE.match(lines[i]))
                skip_level = levels[i] if entry else 0
            if not skip_level:
                body.append(lines[i])
        if any(l.strip() not in ("", "---") and not l.startswith("#") for l in body):
            yield row(data, path, "section", repo, f"{domain}/section/{slug(title)}",
                      f"{domain.replace('-', ' ')}: {title}", records.trim(body), start + 1, domain=domain,
                      keywords=SECTION_KEYWORDS.get(title.lower(), ""))


def index_keywords(repo_root):
    """What the router table in INDEX.md says each runbook is for."""
    index = repo_root / "INDEX.md"
    keywords = {}
    if index.exists():
        for l in index.read_text().splitlines():
            cells = [c.strip() for c in l.strip().strip("|").split("|")]
            for i, cell in enumerate(cells):
                m = re.fullmatch(r"`([\w./-]+\.md)`", cell)
                if l.startswith("|") and m:
                    keywords[m.group(1)] = " ".join(cells[:i])
    return keywords


def runbook_rows(data):
    root = runbook_root(data)
    for repo_root in sorted(p for p in root.glob("*") if p.is_dir()):
        keywords = index_keywords(repo_root)
        for path in sorted(repo_root.rglob("*.md")):
            if path.name == "INDEX.md":
                continue
            relative = path.relative_to(repo_root).as_posix()
            lines = path.read_text().splitlines()
            levels = records.heading_levels(lines)
            starts = [i for i, level in enumerate(levels) if level]
            title = lines[starts[0]].lstrip("# ").strip() if starts else path.stem
            for start, end in zip(starts or [0], starts[1:] + [len(lines)]):
                heading = lines[start].lstrip("# ").strip()
                first = not starts or start == starts[0]
                yield row(data, path, "runbook", repo_root.name,
                          f"runbook/{relative[:-3]}#{slug(heading)}",
                          title if first else f"{title} > {heading}",
                          records.trim(lines[start:end]), start + 1,
                          domain=Path(relative).parts[0] if "/" in relative else "",
                          keywords=keywords.get(relative, "") if first else "")


def collect_rows(data):
    rows = []
    for kb in repo_dirs(data):
        rows += rule_rows(data, kb)
        rows += question_rows(data, kb)
        rows += term_rows(data, kb)
        for record in sorted((kb / "domains").glob("*.md")):
            rows += section_rows(data, kb.name, record, record.stem)
        if (kb / "ubiquitous-language.md").exists():
            rows += section_rows(data, kb.name, kb / "ubiquitous-language.md", "glossary")
    rows += runbook_rows(data)
    return unique_ids(rows)


def unique_ids(rows):
    """Suffix reused IDs with ~2, ~3; a current rule keeps the plain ID over a retired one."""
    seen = Counter()
    for r in sorted(rows, key=lambda r: r["kind"] == "rule" and r["status"] != "current"):
        seen[r["id"]] += 1
        if seen[r["id"]] > 1:
            r["id"] += f"~{seen[r['id']]}"
    return rows


def split_words(text):
    """The words inside CamelCase names, so a plain word finds them."""
    names = re.findall(r"\b[A-Za-z]*[a-z][A-Z][A-Za-z]*\b", text)
    return " ".join(dict.fromkeys(re.sub(r"(?<=[a-z])(?=[A-Z])", " ", n) for n in names))


def statement(body):
    """What an entry itself says, without its evidence, caveats and history."""
    lines, out, inside, labelled = body.splitlines(), [], False, False
    for l in lines:
        if records.SECTION_RE.match(l) or l.startswith("#"):
            inside = l.lstrip("#* ").startswith(STATEMENT_LABELS)
            labelled = labelled or inside
        if inside:
            out.append(l)
    return "\n".join(out) if labelled else body[:600]


def write_index(data, target, stamp):
    target.parent.mkdir(parents=True, exist_ok=True)
    handle, temp = tempfile.mkstemp(dir=target.parent, suffix=".building")
    os.close(handle)
    try:
        db = sqlite3.connect(temp)
        db.execute(f"CREATE TABLE entries ({', '.join(COLUMNS)})")
        db.execute("CREATE TABLE meta (fingerprint)")
        for table in ("search", "statement"):
            db.execute(f"CREATE VIRTUAL TABLE {table} USING fts5("
                       "title, keywords, anchors, body, tokenize='porter unicode61')")
        for number, r in enumerate(collect_rows(data), 1):
            db.execute(f"INSERT INTO entries (rowid, {', '.join(COLUMNS)}) VALUES (?, {', '.join('?' * len(COLUMNS))})",
                       [number] + [r[c] for c in COLUMNS])
            keywords = f"{r['keywords']} {split_words(r['title'])}"
            add = "INSERT INTO {} (rowid, title, keywords, anchors, body) VALUES (?, ?, ?, ?, ?)"
            db.execute(add.format("search"), (number, r["title"], keywords, r["anchors"],
                                              f"{r['body']}\n{r['domain']} {split_words(r['body'])}"))
            db.execute(add.format("statement"),
                       (number, r["title"], f"{keywords} {r['domain']}", "", statement(r["body"])))
        db.execute("CREATE INDEX entries_id ON entries (id)")
        db.execute("INSERT INTO meta VALUES (?)", (stamp,))
        db.commit()
        db.close()
        os.chmod(temp, 0o644)
        os.replace(temp, target)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)


def recorded_fingerprint(target):
    if not target.exists():
        return None
    try:
        db = sqlite3.connect(target)
        try:
            return db.execute("SELECT fingerprint FROM meta").fetchone()[0]
        finally:
            db.close()
    except (sqlite3.Error, TypeError):
        return None


def open_index(data, force=False):
    target = data / "index" / "knowledge.sqlite"
    stamp = fingerprint(data)
    if force or recorded_fingerprint(target) != stamp:
        write_index(data, target, stamp)
    db = sqlite3.connect(target)
    db.row_factory = sqlite3.Row
    return db


def select(db, where=(), params=(), order="rowid"):
    sql = "SELECT * FROM entries" + (" WHERE " + " AND ".join(where) if where else "") + f" ORDER BY {order}"
    return [dict(r) for r in db.execute(sql, params)]


def filters(args, *names):
    where, params = [], []
    for name in names:
        value = getattr(args, name, None)
        if not value:
            continue
        if name == "status":
            where.append("lower(entries.status) LIKE ?")
            params.append(value.lower() + "%")
        elif name == "audience":
            where.append("lower(entries.audience) LIKE ?")
            params.append(f"%{value.lower()}%")
        else:
            where.append(f"entries.{name} = ?")
            params.append(domain_slug(value) if name == "domain" else value)
    return where, params


def match_query(text):
    """An FTS query for free text: any word, neighbouring words as phrases, and other words for the same thing."""
    tokens = re.findall(r"[a-z0-9]+", text.lower())
    words = [w for w in tokens if w not in STOPWORDS] or tokens
    terms = words + [f"{a} {b}" for a, b in zip(tokens, tokens[1:]) if a not in STOPWORDS and b not in STOPWORDS]
    spaced = f" {' '.join(tokens)} "
    for group in SAME_MEANING:
        if any(f" {term} " in spaced for term in group):
            terms += group
    return " OR ".join(f'"{t}"' for t in dict.fromkeys(terms))


def search(db, text, where=(), params=(), limit=10):
    query = match_query(text)
    if not query:
        return []
    retired = f"CASE WHEN entries.status IN ('removed', 'superseded', 'retired', 'deprecated') THEN {RETIRED_WEIGHT} ELSE 1 END"
    sql = (
        f"WITH full AS MATERIALIZED (SELECT rowid AS entry, bm25(search, {COLUMN_WEIGHTS}) AS score"
        " FROM search WHERE search MATCH ?),"
        f" said AS MATERIALIZED (SELECT rowid AS entry, {STATEMENT_WEIGHT} * bm25(statement, {COLUMN_WEIGHTS}) AS score"
        " FROM statement WHERE statement MATCH ?),"
        " scores AS (SELECT entry, sum(score) AS score FROM (SELECT * FROM full UNION ALL SELECT * FROM said)"
        " GROUP BY entry)"
        " SELECT entries.* FROM scores JOIN entries ON entries.rowid = scores.entry"
        + (" WHERE " + " AND ".join(where) if where else "")
        + f" ORDER BY scores.score * {retired} LIMIT ?"
    )
    return [dict(r) for r in db.execute(sql, [query, query, *params, limit])]


def state_of(r):
    if r["kind"] == "rule":
        retired = "" if r["status"] == "current" else r["status"] + " "
        return retired + (r["confidence"] or "unrated")
    if r["kind"] == "question":
        status = r["status"].lower()
        status = status if len(status) <= 40 else status[:39] + "…"
        return " ".join(x for x in (status or "no-status", r["priority"]) if x)
    return "-"


def hit_line(r):
    return "\t".join([r["id"], r["kind"], state_of(r), f"{r['path']}:{r['line']}", r["title"]])


def as_json(rows):
    out = []
    for r in rows:
        out.append({**r, "anchors": r["anchors"].splitlines(), "file": str(data_dir() / r["path"])})
    print(json.dumps(out, indent=2))


def show(args, rows, empty="No matches."):
    if args.json:
        as_json(rows)
    elif rows:
        print("\n".join(map(hit_line, rows)))
    else:
        print(empty)


def print_entry(r):
    print(hit_line(r) + "\n")
    print(r["body"])


def cmd_search(args, db, data):
    where, params = filters(args, "repo", "kind", "status")
    show(args, search(db, args.text, where, params, args.limit))


def cmd_get(args, db, data):
    rows = select(db, ["(id = ? OR substr(id, 1, ?) = ?)"], [args.id, len(args.id) + 1, args.id + "~"])
    if not rows:
        print(f"No entry with id {args.id}. Find ids with: knowledge.py search \"<text>\"", file=sys.stderr)
        return 2
    if args.json:
        as_json(rows)
        return 0
    for i, r in enumerate(rows):
        if i:
            print("\n")
        print_entry(r)


def cmd_file(args, db, data):
    files = [records.normalize(f) for f in args.paths]
    rows = [
        r for r in select(db, ["repo = ?", "kind IN ('rule', 'question', 'term')"], [args.repo])
        if any(records.matches(a, f) for a in r["anchors"].splitlines() if "#" not in a for f in files)
        and not (r["kind"] == "question" and records.CLOSED_RE.match(r["status"].lower()))
        and not (r["kind"] == "rule" and r["status"] != "current")
    ]
    kb = data / "output" / "knowledge-extraction" / args.repo
    sha = records.extraction_state(kb).get("last_extracted_sha", "")
    checkout = Path(args.sources) if args.sources else data / "sources" / args.repo
    has_checkout = records.has_ref(checkout, args.ref)
    changed = records.changed_since(checkout, sha, args.ref, files) if has_checkout and sha else []
    if has_checkout:
        for r in rows:
            symbols = [a.split("#", 1) for a in r["anchors"].splitlines() if "#" in a]
            r["notes"] = records.symbol_notes(symbols, files, checkout, args.ref)

    if args.json:
        print(json.dumps({"changed": changed, "checked_ref": has_checkout, "entries": [
            {**r, "anchors": r["anchors"].splitlines()} for r in rows]}, indent=2))
        return
    if not has_checkout:
        print(f"No {args.ref} in {checkout}; commits since extraction and symbols not checked.")
    if changed:
        print(f"Changed since extraction at {sha[:10]}:")
        print("\n".join(changed))
    if not rows:
        print("No recorded rules, questions or terms for these files.")
    for r in sorted(rows, key=lambda r: KINDS.index(r["kind"])):
        print(hit_line(r))
        for note in r.get("notes", []):
            print(f"    {note}")


def related_terms(db, entry):
    block = labelled_block(entry["body"].splitlines(), "Related")
    listed = re.sub(r"\*\*[^*]+\*\*|\]\([^)]*\)|[\[`]", "", block)
    names = [n.strip(" -.") for n in re.split(r"[,\n;]", listed)]
    ids = [f"{entry['repo']}/term/{slug(name)}" for name in names if slug(name)]
    return select(db, [f"id IN ({', '.join('?' * len(ids))})"], ids) if ids else []


def cmd_term(args, db, data):
    wanted = slug(args.word)
    terms = select(db, ["kind = 'term'"])
    exact = [t for t in terms if slug(t["title"]) == wanted or slug(t["title"].split(" (")[0]) == wanted]
    named = [t for t in terms if t not in exact and re.search(rf"(^|-){re.escape(wanted)}", slug(t["title"]))]
    related = {t["id"]: t for e in exact for t in related_terms(db, e)}
    related.update({t["id"]: t for t in named})
    related = [t for t in related.values() if t not in exact]
    if not (exact or related):
        related = search(db, args.word, ["entries.kind = 'term'"], limit=10)
    if args.json:
        as_json(exact + related)
        return
    if not (exact or related):
        print(f"No term matches {args.word}.")
    for t in exact:
        print_entry(t)
        print()
    if related:
        print("Related terms:")
        print("\n".join(map(hit_line, related)))


def cmd_questions(args, db, data):
    where, params = filters(args, "repo", "domain", "audience", "status")
    show(args, select(db, ["kind = 'question'", *where], params), "No questions match.")


def cmd_stats(args, db, data):
    counts = {}
    for repo, kind, number in db.execute("SELECT repo, kind, count(*) FROM entries GROUP BY repo, kind"):
        counts.setdefault(repo, {})[kind] = number
    if args.json:
        print(json.dumps(counts, indent=2))
        return
    for repo in sorted(counts):
        print(repo + "\t" + "\t".join(f"{k} {counts[repo][k]}" for k in KINDS if k in counts[repo]))


def missed_headings(db, data):
    indexed = {(r["path"], r["line"]) for r in db.execute("SELECT path, line FROM entries")}
    missed = []
    for kb in repo_dirs(data):
        for path in source_files(data):
            if kb not in path.parents:
                continue
            relative = path.relative_to(data).as_posix()
            for number, line in enumerate(path.read_text().splitlines(), 1):
                if MUST_INDEX_RE.match(line) and (relative, number) not in indexed:
                    missed.append(f"{relative}:{number}\t{line}")
    return missed


def cmd_build(args, db, data):
    cmd_stats(args, db, data)
    if not args.json:
        missed = missed_headings(db, data)
        print(f"not indexed: {chr(10).join(missed) if missed else 'none'}")


def cmd_eval(args, db, data):
    path = data / "output" / "knowledge-extraction" / "index-eval.json"
    if not path.exists():
        print(f"No eval set at {path}", file=sys.stderr)
        return 2
    cases = json.loads(path.read_text())
    misses = []
    for case in cases:
        top = [r["id"] for r in search(db, case["query"], limit=3)]
        if not set(top) & set(case["expect"]):
            misses.append({"query": case["query"], "expect": case["expect"], "got": top})
    if args.json:
        print(json.dumps({"hits": len(cases) - len(misses), "total": len(cases), "misses": misses}, indent=2))
        return
    print(f"hit@3: {len(cases) - len(misses)}/{len(cases)}")
    for miss in misses:
        print(f"miss: {miss['query']}\n  expected: {', '.join(miss['expect'])}\n  got: {', '.join(miss['got'])}")


def history_path(data):
    return data / "output" / "knowledge-extraction" / "quality.jsonl"


def read_history(data, repo, kind):
    path = history_path(data)
    entries = []
    for text in path.read_text().splitlines() if path.exists() else []:
        try:
            entry = json.loads(text)
        except json.JSONDecodeError:
            continue
        if entry.get("repo") == repo and entry.get("kind") == kind:
            entries.append(entry)
    return entries


def append_history(data, entry):
    path = history_path(data)
    unterminated = path.exists() and path.read_bytes()[-1:] not in (b"", b"\n")
    with path.open("a") as history:
        history.write(("\n" if unterminated else "") + json.dumps(entry) + "\n")


def git_head(checkout, ref):
    return (records.git(checkout, "rev-parse", "--verify", "--quiet", ref) or "").strip()


def measurement(data, repo, kind):
    return {"kind": kind, "date": date.today().isoformat(), "repo": repo,
            "data_head": git_head(data, "HEAD"), "app_sha": git_head(data / "sources" / repo, "origin/main")}


def all_rules(data, kb):
    return unique_ids(list(rule_rows(data, kb)))


def live(rules):
    return [r for r in rules if r["status"] == "current"]


def share(count, total):
    return {"share": count / total if total else None, "count": count, "rules": total}


def written_intent(rule):
    """The parts of a rule that say where it came from."""
    cited = [l for l in rule["body"].splitlines() if PROVENANCE_RE.match(l)]
    return "\n".join([rule["sources"], *cited])


class AppHistory:
    """What the app's origin/main holds, and what changed on it since a commit."""

    def __init__(self, checkout, sha):
        self.checkout, self.sha = checkout, sha
        self.files = (records.git(checkout, "ls-tree", "-r", "--name-only", sha) or "").splitlines()
        self.resolved, self.changed, self.sources = {}, {}, {}

    def matching(self, anchor):
        if anchor not in self.resolved:
            self.resolved[anchor] = [f for f in self.files if records.matches(anchor, f)]
        return self.resolved[anchor]

    def source(self, path):
        if path not in self.sources:
            self.sources[path] = records.git(self.checkout, "show", f"{self.sha}:{path}") or ""
        return self.sources[path]

    def changed_since(self, base):
        if base not in self.changed:
            log = records.git(self.checkout, "log", "--no-renames", "--name-only", "--format=", f"{base}..{self.sha}")
            self.changed[base] = set((log or "").split("\n"))
        return self.changed[base]

    def is_after(self, later, earlier):
        return records.git(self.checkout, "merge-base", "--is-ancestor", earlier, later) is not None

    def verdict(self, anchors, base):
        files = []
        for anchor in anchors:
            path, _, symbol = anchor.partition("#")
            found = self.matching(path)
            if not found or symbol and not any(records.symbol_line(self.source(f), symbol) for f in found):
                return "gone"
            files += found
        return "changed" if self.changed_since(base).intersection(files) else "fresh"


def freshness(data, repo, rules):
    anchored = [r for r in rules if r["anchors"]]
    unanchored = len(rules) - len(anchored)
    checkout = data / "sources" / repo
    head = git_head(checkout, "origin/main")
    extracted = records.extraction_state(data / "output" / "knowledge-extraction" / repo).get("last_extracted_sha", "")
    if not (head and extracted and git_head(checkout, f"{extracted}^{{commit}}")):
        return {**share(0, 0), "changed": 0, "gone": 0, "unanchored": unanchored}
    app = AppHistory(checkout, head)
    verified = {}
    for sample in read_history(data, repo, "verification"):
        for ident in sample["rules"]:
            if sample["app_sha"] and app.is_after(sample["app_sha"], extracted):
                verified[ident] = sample["app_sha"]
    verdicts = Counter(app.verdict(r["anchors"].splitlines(), verified.get(r["id"], extracted)) for r in anchored)
    return {**share(verdicts["fresh"], len(anchored)), "changed": verdicts["changed"], "gone": verdicts["gone"],
            "unanchored": unanchored}


def open_unknowns(data, kb, rule_count):
    weight, still_open, unreviewed = 0, 0, 0
    for q in records.parse_questions(kb, include_closed=True):
        status = q["status"].lower()
        unreviewed += status.startswith(AGENT_ANSWERED)
        if not records.CLOSED_RE.match(status):
            priority = q["priority"].lower().split()
            weight += PRIORITY_WEIGHTS.get(priority[0] if priority else "", UNRATED_WEIGHT)
            still_open += 1
    return {"score": 100 * weight / rule_count, "weight": weight, "open": still_open, "rules": rule_count,
            "agent_unreviewed": unreviewed}


def wilson(proportion, total):
    spread = Z_90 ** 2 / total
    centre = proportion + spread / 2
    margin = Z_90 * math.sqrt(proportion * (1 - proportion) / total + spread / (4 * total))
    return max(0.0, (centre - margin) / (1 + spread)), min(1.0, (centre + margin) / (1 + spread))


def accuracy(data, repo):
    samples = read_history(data, repo, "verification")[-POOLED_SAMPLES:]
    pooled = {v: sum(s[v] for s in samples) for v in VERDICTS}
    total = sum(pooled.values())
    if not total:
        return None
    proportion = (pooled["holds"] + pooled["partly"] / 2) / total
    low, high = wilson(proportion, total)
    return {"share": proportion, "low": low, "high": high, **pooled, "rules": total, "samples": len(samples)}


def score(data, kb):
    rules = live(all_rules(data, kb))
    person = [r for r in rules if PERSON_RE.search(written_intent(r))]
    grounded = [r for r in rules if PERSON_RE.search(written_intent(r)) or TICKET_OR_PR_RE.search(written_intent(r))]
    fresh = freshness(data, kb.name, rules)
    measured = accuracy(data, kb.name)
    return {
        **measurement(data, kb.name, "scores"),
        "grounding": share(len(grounded), len(rules)),
        "person_confirmed": share(len(person), len(rules)),
        "freshness": fresh,
        "open_unknowns": open_unknowns(data, kb, len(rules)),
        "accuracy": measured,
        "trusted_share": measured["share"] * fresh["share"] if measured and fresh["share"] is not None else None,
    }


def scored_repos(data, wanted=None):
    repos = [kb for kb in repo_dirs(data) if (not wanted or kb.name == wanted) and live(all_rules(data, kb))]
    if wanted and not repos:
        print(f"No recorded rules for {wanted}.", file=sys.stderr)
    return repos


def percent(value):
    return "-" if value is None else f"{value:.0%}"


def trend_value(entry, keys):
    for key in keys:
        entry = (entry or {}).get(key)
    return entry


def quality_table(scores):
    rows = [["repo", "rules", "grounded", "person", "fresh", "unanchored", "unknowns/100", "agent-unreviewed",
             "accuracy (90%)", "trusted"]]
    for s in scores:
        measured = s["accuracy"]
        rows.append([
            s["repo"], str(s["grounding"]["rules"]), percent(s["grounding"]["share"]),
            percent(s["person_confirmed"]["share"]),
            "not measured" if s["freshness"]["share"] is None else percent(s["freshness"]["share"]),
            str(s["freshness"]["unanchored"]), f"{s['open_unknowns']['score']:.1f}",
            str(s["open_unknowns"]["agent_unreviewed"]),
            "not measured" if not measured else
            f"{measured['share']:.0%} ({measured['low'] * 100:.0f}-{measured['high'] * 100:.0f})",
            percent(s["trusted_share"]),
        ])
    widths = [max(map(len, column)) for column in zip(*rows)]
    return "\n".join("  ".join(cell.ljust(w) for cell, w in zip(row, widths)).rstrip() for row in rows)


def trend_lines(scores):
    lines = []
    for s in scores:
        for label, keys in TRENDS.items():
            values = [trend_value(entry, keys) for entry in s["history"]]
            if any(v is not None for v in values):
                shown = [f"{v:.1f}" if v is not None and keys[0] == "open_unknowns" else percent(v) for v in values]
                lines.append(f"{s['repo']}  {label}: {' > '.join(shown)}")
    return lines


def cmd_quality(args, data):
    repos = scored_repos(data, args.repo)
    if args.repo and not repos:
        return 2
    scores = [score(data, kb) for kb in repos]
    if args.record:
        for s in scores:
            append_history(data, s)
    for s in scores:
        s["history"] = read_history(data, s["repo"], "scores")[-TREND_LENGTH:]
    if args.json:
        print(json.dumps(scores, indent=2))
        return
    print(quality_table(scores))
    trends = trend_lines(scores)
    if trends:
        print(f"\nLast {TREND_LENGTH} recorded, oldest first:")
        print("\n".join(trends))


def spread_sample(rules, size, seed):
    """Every rule equally likely, and each domain within one of its proportional share."""
    rng = random.Random(seed)
    domains = {}
    for r in sorted(rules, key=lambda r: r["id"]):
        domains.setdefault(r["domain"], []).append(r)
    order = list(domains)
    rng.shuffle(order)
    lined_up = [r for d in order for r in rng.sample(domains[d], len(domains[d]))]
    size = min(size, len(lined_up))
    if size <= 0:
        return []
    start = rng.randrange(len(lined_up))
    picked = [lined_up[(start + i * len(lined_up)) // size % len(lined_up)] for i in range(size)]
    return sorted(picked, key=lambda r: r["id"])


def cmd_quality_sample(args, data):
    repos = scored_repos(data, args.name)
    if not repos:
        return 2
    picked = spread_sample(live(all_rules(data, repos[0])), args.n, args.seed)
    if args.json:
        as_json(picked)
        return
    for r in picked:
        print(f"{r['id']}\t{r['path']}:{r['line']}")


def cmd_quality_verified(args, data):
    repos = scored_repos(data, args.name)
    if not repos:
        return 2
    counts = {v: getattr(args, v) for v in VERDICTS}
    if min(counts.values()) < 0 or not sum(counts.values()):
        print("Counts must be zero or more, and add up to at least one rule.", file=sys.stderr)
        return 2
    rules = [i.strip() for i in args.rules.split(",") if i.strip()]
    unknown = sorted(set(rules) - {r["id"] for r in all_rules(data, repos[0])})
    if unknown:
        print(f"No rule with id {', '.join(unknown)}.", file=sys.stderr)
        return 2
    entry = {**measurement(data, args.name, "verification"), "seed": args.seed, **counts, "rules": rules}
    append_history(data, entry)
    print(json.dumps(entry) if args.json else f"Recorded {sum(counts.values())} verified rules for {args.name}.")


def add_quality_parser(commands):
    quality = commands.add_parser("quality")
    quality.add_argument("--repo")
    quality.add_argument("--json", action="store_true")
    quality.add_argument("--record", action="store_true")
    quality.set_defaults(handler=cmd_quality, needs_index=False)
    actions = quality.add_subparsers()

    def action(name, handler):
        sub = actions.add_parser(name)
        sub.add_argument("name", metavar="repo")
        sub.add_argument("--json", action="store_true", default=argparse.SUPPRESS)
        sub.set_defaults(handler=handler)
        return sub

    sub = action("sample", cmd_quality_sample)
    sub.add_argument("--n", type=int, default=20)
    sub.add_argument("--seed", required=True)
    sub = action("verified", cmd_quality_verified)
    for verdict in VERDICTS:
        sub.add_argument(f"--{verdict}", type=int, required=True)
    sub.add_argument("--rules", default="")
    sub.add_argument("--seed", default="")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)

    def command(name, handler):
        sub = commands.add_parser(name)
        sub.add_argument("--json", action="store_true")
        sub.set_defaults(handler=handler)
        return sub

    sub = command("search", cmd_search)
    sub.add_argument("text")
    sub.add_argument("--repo")
    sub.add_argument("--kind", choices=KINDS)
    sub.add_argument("--status")
    sub.add_argument("--limit", type=int, default=10)
    command("get", cmd_get).add_argument("id")
    sub = command("file", cmd_file)
    sub.add_argument("repo")
    sub.add_argument("paths", nargs="+")
    sub.add_argument("--sources")
    sub.add_argument("--ref", default="origin/main")
    command("term", cmd_term).add_argument("word")
    sub = command("questions", cmd_questions)
    for name in ("--repo", "--domain", "--audience", "--status"):
        sub.add_argument(name)
    command("stats", cmd_stats)
    command("build", cmd_build)
    command("eval", cmd_eval)
    add_quality_parser(commands)

    args = parser.parse_args()
    data = data_dir()
    if not source_files(data):
        print(f"No knowledge under {data / 'output'}.")
        return 0
    if not getattr(args, "needs_index", True):
        return args.handler(args, data) or 0
    db = open_index(data, force=args.command == "build")
    return args.handler(args, db, data) or 0


if __name__ == "__main__":
    sys.exit(main())
