#!/usr/bin/env python3
"""Print how much change each product domain took, month by month.

Usage: domain-load.py <repo> [--sources <checkout>] [--ref <ref>] [--since <date>]
       domain-load.py <repo> [--sources <checkout>] [--ref <ref>] --change <head>
       domain-load.py <repo> [--sources <checkout>] [--ref <ref>] --propose-limits <start>..<end>

Reads the domain records in $GREYBEARD_DATA/output/knowledge-extraction/<repo>/ and the
first-parent history of <ref>, and prints two measures: breadth (changes, authors, active
domains and new directories per month) and crowding (authors per domain and how much of
the work the top two did). With --change it prints a gauge instead: the last 30 days with
that pending change added, each measure drawn as a bar against its limit, with a second
mark at the usual pace of the 30-day windows before. Limits are pinned by a person in
$GREYBEARD_DATA/overlays/saturation/<repo>.json; a measure with no pinned limit uses 1.5x
the usual. --propose-limits prints that file's content from a chosen calm period.
Stdlib only. It doesn't fetch.
"""
import argparse
import collections
import datetime
import importlib.util
import json
import math
import os
import re
import statistics
import subprocess
import sys
from pathlib import Path

ACTIVE_CHANGES = 3
DOMAIN_SHARE_OF_CHANGE = 0.25
DIRECTORY_MAJORITY = 0.6
RETOUCH_DAYS = 14
CROWDED_AUTHORS = 4
CROWDED_TOP_TWO = 50
CONCENTRATED_CHANGES = 10
CONCENTRATED_TOP_TWO = 80
DEFAULT_WINDOW_DAYS = 183

WINDOW_DAYS = 30
EARLIER_WINDOWS = 5
LIMIT_OVER_USUAL = 1.5
LOWEST_LIMITS = {"changes": 1, "active domains": 1, "new directories": 2}
LOWEST_DOMAIN_LIMIT = ACTIVE_CHANGES
BAR_WIDTH = 20
BAR_OVERFLOW = 10
LIMIT_MARK = "│"
USUAL_MARK = "┊"

TEST_DIRS = {"spec", "test", "tests", "__tests__"}
TEST_SUFFIX_RE = re.compile(r"(_spec|_test|\.test|\.spec)(?=\.[^./]+$)")
IGNORED_RE = re.compile(
    r"(^|/)(vendor|node_modules|generated|dist)/"
    r"|(^|/)(Gemfile\.lock|package-lock\.json|yarn\.lock|pnpm-lock\.yaml|schema\.rb|structure\.sql)$"
)
NOT_PRODUCT_CODE_RE = re.compile(r"(^|/)\.|^docs/|\.(md|png|jpe?g|gif|svg|ico|pdf)$")
DAY_RE = re.compile(r"\d{4}-\d{2}-\d{2}")
RECORD_SEPARATOR, FIELD_SEPARATOR = "\x1e", "\x1f"


def load_domain_context():
    spec = importlib.util.spec_from_file_location("domain_context", Path(__file__).with_name("domain-context.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


records = load_domain_context()


def git(checkout, *args):
    result = subprocess.run(["git", "-C", str(checkout), *args], capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def tested_file(path):
    parts = [part for part in path.split("/") if part not in TEST_DIRS]
    return TEST_SUFFIX_RE.sub("", "/".join(parts))


def is_test(path):
    return tested_file(path) != path


def is_product_code(path):
    return not is_test(path) and not NOT_PRODUCT_CODE_RE.search(path)


def ancestors(path):
    parts = path.split("/")[:-1]
    return ["/".join(parts[:i]) for i in range(1, len(parts) + 1)]


class DomainMap:
    """Which domains a file belongs to, from the paths the domain records name."""

    def __init__(self, kb):
        self.exact = collections.defaultdict(set)
        self.names = sorted(record.stem for record in (kb / "domains").glob("*.md"))
        mentioned_patterns = collections.defaultdict(set)
        for record in sorted((kb / "domains").glob("*.md")):
            for token in records.BACKTICK_RE.findall(record.read_text()):
                match = records.PATH_RE.match(token.strip())
                if not match or "/" not in match.group(1).strip("/"):
                    continue
                path = records.normalize(match.group(1))
                is_pattern = path.endswith("/") or any(c in path for c in "*?[")
                (mentioned_patterns if is_pattern else self.exact)[path].add(record.stem)
        self.patterns = {
            pattern: owners
            for pattern, domains in mentioned_patterns.items()
            if (owners := {d for d in domains if self.holds_most_of(d, pattern)})
        }

        self.by_name = collections.defaultdict(list)
        self.directory_votes = collections.defaultdict(collections.Counter)
        for path, domains in self.exact.items():
            self.by_name[path.rsplit("/", 1)[-1]].append(path)
            for domain in domains:
                self.directory_votes[path.rsplit("/", 1)[0]][domain] += 1
        self.cache = {}

    def holds_most_of(self, domain, pattern):
        inside = [domains for path, domains in self.exact.items() if records.matches(pattern, path)]
        return not inside or sum(domain in domains for domains in inside) / len(inside) >= DIRECTORY_MAJORITY

    def domains_for(self, path):
        if path not in self.cache:
            self.cache[path] = self.lookup(tested_file(path))
        return self.cache[path]

    def lookup(self, path):
        recorded = set(self.exact.get(path, ()))
        for pattern, domains in self.patterns.items():
            if records.matches(pattern, path):
                recorded |= domains
        for candidate in self.by_name.get(path.rsplit("/", 1)[-1], ()):
            if candidate.endswith("/" + path):
                recorded |= self.exact[candidate]
        if recorded:
            return recorded, "record"

        for directory in reversed(ancestors(path)[1:]):
            votes = self.directory_votes.get(directory)
            if not votes:
                continue
            domain, count = votes.most_common(1)[0]
            if count / sum(votes.values()) >= DIRECTORY_MAJORITY:
                return {domain}, "directory"
            break
        return set(), "unmatched"


def read_changes(checkout, ref, since):
    log = git(
        checkout, "log", ref, "--first-parent", "-m", "--reverse", "--name-status", "--no-renames",
        f"--since={since}", "--date=format:%Y-%m-%d",
        f"--format={RECORD_SEPARATOR}%cd{FIELD_SEPARATOR}%an",
    )
    changes = []
    for entry in (log or "").split(RECORD_SEPARATOR)[1:]:
        header, *lines = entry.split("\n")
        day, author = header.split(FIELD_SEPARATOR)
        files = [tuple(line.split("\t", 1)) for line in lines if re.match(r"^[AMD]\t", line)]
        changes.append({
            "day": datetime.date.fromisoformat(day),
            "month": day[:7],
            "author": author,
            "files": [(status, path) for status, path in files if not IGNORED_RE.search(path)],
        })
    return changes


def assign_domains(changes, domain_map):
    matched_by = collections.Counter()
    for change in changes:
        hits = collections.Counter()
        for _, path in change["files"]:
            domains, how = domain_map.domains_for(path)
            matched_by[how] += 1
            hits.update(domains)
        total = sum(hits.values())
        change["domains"] = [d for d, n in hits.items() if n / total >= DOMAIN_SHARE_OF_CHANGE]
    return matched_by


def find_new_directories(changes, existing):
    """Top-most directories created by each change, counting product code only."""
    created_in_window = set()
    for change in changes:
        change["new_directories"] = []
        for status, path in change["files"]:
            if status != "A" or not is_product_code(path):
                continue
            directories = ancestors(path)
            created = [d for d in directories if d not in existing]
            if created and created_in_window.isdisjoint(directories):
                change["new_directories"].append(created[0])
                created_in_window.add(created[0])
            existing.update(created)


def mark_retouches(changes):
    last_touch = {}
    for change in changes:
        change["retouch"] = any(
            path in last_touch
            and last_touch[path][1] != change["author"]
            and (change["day"] - last_touch[path][0]).days <= RETOUCH_DAYS
            for _, path in change["files"]
        )
        for _, path in change["files"]:
            last_touch[path] = (change["day"], change["author"])


def percent(part, whole):
    return int(part * 100 / whole + 0.5) if whole else 0


def counted(n, noun):
    return f"{n} {noun}{'' if n == 1 else 's'}"


def shape(changes, authors, top_two):
    if authors >= CROWDED_AUTHORS and top_two <= CROWDED_TOP_TWO:
        return "crowded"
    if changes >= CONCENTRATED_CHANGES and top_two >= CONCENTRATED_TOP_TWO:
        return "concentrated"
    return ""


def domain_rows(changes):
    by_month_domain = collections.defaultdict(list)
    for change in changes:
        for domain in change["domains"]:
            by_month_domain[(change["month"], domain)].append(change["author"])
    rows = []
    for (month, domain), authors in by_month_domain.items():
        if len(authors) < ACTIVE_CHANGES:
            continue
        per_author = collections.Counter(authors)
        top_two = percent(sum(n for _, n in per_author.most_common(2)), len(authors))
        rows.append((month, domain, len(authors), len(per_author), top_two))
    return sorted(rows, key=lambda row: (row[0], -row[2], row[1]))


def print_report(repo, ref, since, changes, bot_changes, matched_by):
    authors = {c["author"] for c in changes}
    print(f"# Domain load: {repo}")
    print(f"{ref} from {since} to {changes[-1]['day']}: {counted(len(changes), 'change')} by {counted(len(authors), 'author')}.")
    if bot_changes:
        print(f"Left out: {counted(bot_changes, 'change')} by bots.")
    files = sum(matched_by.values())
    print(
        f"Files matched to a domain: {percent(matched_by['record'], files)}% by record, "
        f"{percent(matched_by['directory'], files)}% by directory, {percent(matched_by['unmatched'], files)}% unmatched."
    )

    rows = domain_rows(changes)
    months = sorted({c["month"] for c in changes})

    print("\n## Breadth by month\n")
    print("| Month | Changes | Authors | Active domains | New directories | Files added | Re-touched across authors |")
    print("|---|---|---|---|---|---|---|")
    for month in months:
        in_month = [c for c in changes if c["month"] == month]
        added = sum(1 for c in in_month for status, path in c["files"] if status == "A" and is_product_code(path))
        print(
            f"| {month} | {len(in_month)} | {len({c['author'] for c in in_month})} "
            f"| {sum(1 for row in rows if row[0] == month)} | {sum(len(c['new_directories']) for c in in_month)} "
            f"| {added} | {percent(sum(c['retouch'] for c in in_month), len(in_month))}% |"
        )
    print(
        f"\nAn active domain has {ACTIVE_CHANGES} or more changes in the month. A change counts toward a domain "
        f"that holds at least {percent(DOMAIN_SHARE_OF_CHANGE, 1)}% of its matched files. Re-touched across authors: "
        f"changes to a file a different author changed in the {RETOUCH_DAYS} days before."
    )

    if any(c["new_directories"] for c in changes):
        print("\n## New directories\n")
        for month in months:
            created = [d for c in changes if c["month"] == month for d in c["new_directories"]]
            if created:
                print(f"- {month}: {', '.join(created)}")

    if rows:
        print("\n## Crowding by domain\n")
        print("| Month | Domain | Changes | Authors | Top two authors | Shape |")
        print("|---|---|---|---|---|---|")
        for month, domain, count, author_count, top_two in rows:
            label = shape(count, author_count, top_two)
            print(f"| {month} | {domain} | {count} | {author_count} | {top_two}% |{' ' + label if label else ''} |")
        print(
            f"\nCrowded: {CROWDED_AUTHORS} or more authors, and the top two made {CROWDED_TOP_TWO}% of the changes or fewer. "
            f"Concentrated: {CONCENTRATED_CHANGES} or more changes, and the top two made {CONCENTRATED_TOP_TWO}% or more. "
            f"Only active domains are listed."
        )


def read_pending_change(checkout, ref, head):
    diff = git(checkout, "diff", "--name-status", "--no-renames", f"{ref}...{head}")
    files = [tuple(line.split("\t", 1)) for line in (diff or "").split("\n") if re.match(r"^[AMD]\t", line)]
    return {
        "author": (git(checkout, "log", "-1", "--format=%an", head) or "").strip(),
        "files": [(status, path) for status, path in files if not IGNORED_RE.search(path)],
    }


def directories_before(checkout, ref, moment):
    commit = (git(checkout, "rev-list", "-1", "--first-parent", f"--before={moment}", ref) or "").strip()
    tree = git(checkout, "ls-tree", "-r", "-d", "--name-only", commit) if commit else ""
    return bool(commit), set((tree or "").split("\n"))


def window_measures(changes, domains):
    per_domain = collections.Counter(d for c in changes for d in c["domains"])
    measures = {
        "changes": len(changes),
        "active domains": sum(1 for n in per_domain.values() if n >= ACTIVE_CHANGES),
        "new directories": sum(len(c["new_directories"]) for c in changes),
    }
    measures.update({domain: per_domain[domain] for domain in domains})
    return measures


def lowest_limit(label):
    return LOWEST_LIMITS.get(label, LOWEST_DOMAIN_LIMIT)


def limit_for(usual, label):
    return max(lowest_limit(label), math.ceil(LIMIT_OVER_USUAL * usual))


def read_pinned_limits(data, repo):
    path = data / "overlays" / "saturation" / f"{repo}.json"
    if not path.exists():
        return "", {}
    pinned = json.loads(path.read_text())
    return pinned.get("basis", ""), {**pinned.get("domains", {}), **pinned.get("app", {})}


def bar(value, limit, usual):
    cells = BAR_WIDTH + BAR_OVERFLOW
    filled = min(int(value * BAR_WIDTH / limit + 0.5), cells)
    drawn = ["█" if i < filled else "░" if i < BAR_WIDTH else " " for i in range(cells)]
    if usual is not None:
        mark = min(max(int(usual * BAR_WIDTH / limit + 0.5), 1), cells)
        if usual > limit:
            mark = max(mark, BAR_WIDTH + 1)
        drawn[mark - 1] = USUAL_MARK
    return ("".join(drawn[:BAR_WIDTH]) + LIMIT_MARK + "".join(drawn[BAR_WIDTH:])).rstrip()


def verdict(before, after, limit):
    if after > limit:
        return "over, crossed by this change" if before <= limit else "over"
    return "at limit" if after == limit else ""


def authors_note(authors_before, author):
    authors_after = authors_before + [author]
    per_author = collections.Counter(authors_after)
    top_two = percent(sum(n for _, n in per_author.most_common(2)), len(authors_after))
    note = counted(len(per_author), "author")
    if author not in authors_before:
        note += ", one new with this change"
    label = shape(len(authors_after), len(per_author), top_two)
    return f"{note}, {label}" if label else note


def gauge_row(label, width, value, limit, usual, note):
    if limit is None:
        return f"{label:<{width}}  {value:>3}  {note}".rstrip()
    usual_text = f"usual {usual:<4g}" if usual is not None else ""
    drawn = bar(value, limit, usual)
    return f"{label:<{width}}  {drawn:<{BAR_WIDTH + 1 + BAR_OVERFLOW}}  {value:>3} / {limit:<3}  {usual_text}  {note}".rstrip()


def gauge_legend(basis, any_pinned, any_rolling, earlier_days):
    usual = f"the usual {WINDOW_DAYS} days over the {earlier_days} days before"
    if not any_pinned:
        return f"Each bar fills to its limit at {LIMIT_MARK}: {LIMIT_OVER_USUAL}x {usual}. {USUAL_MARK} marks the usual."
    legend = f"Each bar fills to its limit at {LIMIT_MARK}, pinned from {basis}."
    if any_rolling:
        legend += f" A row marked rolling uses {LIMIT_OVER_USUAL}x the usual."
    if earlier_days:
        legend += f" {USUAL_MARK} marks {usual}."
    return legend


def print_gauge(repo, checkout, ref, head, kb, pinned_basis, pinned_limits):
    pending = read_pending_change(checkout, ref, head)
    if not pending["files"]:
        print(f"{head} has no changes against {ref}.")
        return

    tip_day = datetime.date.fromisoformat(git(checkout, "log", "-1", "--format=%cd", "--date=format:%Y-%m-%d", ref).strip())
    window_start = f"{tip_day - datetime.timedelta(days=WINDOW_DAYS * (EARLIER_WINDOWS + 1) - 1)}T00:00:00"
    everyone = read_changes(checkout, ref, window_start)
    has_older_history, existing_directories = directories_before(checkout, ref, window_start)

    def window_of(change):
        return max(0, (tip_day - change["day"]).days // WINDOW_DAYS)

    earlier_windows = range(1, EARLIER_WINDOWS + 1 if has_older_history else window_of(everyone[0]))
    changes = [c for c in everyone if "[bot]" not in c["author"]]
    assign_domains(changes + [pending], DomainMap(kb))
    find_new_directories(changes, existing_directories)
    find_new_directories([pending], existing_directories)

    domains = sorted(pending["domains"])
    by_window = collections.defaultdict(list)
    for change in changes:
        by_window[window_of(change)].append(change)
    before = window_measures(by_window[0], domains)
    after = window_measures(by_window[0] + [pending], domains)
    earlier = [window_measures(by_window[w], domains) for w in earlier_windows]

    notes = {"new directories": f"+{len(pending['new_directories'])} from this change" if pending["new_directories"] else ""}
    for domain in domains:
        notes[domain] = authors_note([c["author"] for c in by_window[0] if domain in c["domains"]], pending["author"])

    rows, over, drifted = [], [], []
    for label, value in after.items():
        usual = statistics.median(window[label] for window in earlier) if earlier else None
        pinned = pinned_limits.get(label)
        limit = pinned if pinned is not None else limit_for(usual, label) if earlier else None
        rolling = pinned is None and limit is not None
        if limit is not None and value > limit:
            over.append(label)
        if pinned is not None and usual is not None and usual > pinned:
            drifted.append(label)
        note = " · ".join(filter(None, [
            verdict(before[label], value, limit) if limit is not None else "",
            "rolling limit" if rolling and pinned_limits else "",
            notes.get(label, ""),
        ]))
        rows.append((label, value, limit, usual, note, rolling))

    label_width = max(len(label) for label in after)
    any_limit = any(limit is not None for _, _, limit, *_ in rows)
    print(f"Saturation · {repo} · {WINDOW_DAYS} days to {tip_day}, with this change")
    if any_limit:
        any_pinned = any(label in pinned_limits for label in after)
        any_rolling = any(rolling for *_, rolling in rows)
        print(gauge_legend(pinned_basis, any_pinned, any_rolling, WINDOW_DAYS * len(earlier)) + "\n")
    for label, value, limit, usual, note, _ in rows:
        print(gauge_row(label, label_width, value, limit, usual, note))
    if not domains:
        print("This change matches no recorded domain.")

    if not any_limit:
        print(f"\nNo limits yet: {ref} has no full {WINDOW_DAYS} days of history before this window.")
        return
    print(f"\nOver the limit: {', '.join(over)}." if over else "\nWithin every limit.")
    if drifted:
        print(f"Usual pace is past the pinned limit: {', '.join(drifted)}.")


def propose_limits(checkout, ref, kb, period):
    start, end = (datetime.date.fromisoformat(day) for day in period.split(".."))
    windows = ((end - start).days + 1) // WINDOW_DAYS
    if windows < 1:
        print(f"No full {WINDOW_DAYS} days between {start} and {end}.")
        return 1

    def window_of(change):
        return (end - change["day"]).days // WINDOW_DAYS

    changes = [
        c for c in read_changes(checkout, ref, f"{start}T00:00:00")
        if "[bot]" not in c["author"] and c["day"] <= end and window_of(c) < windows
    ]
    domain_map = DomainMap(kb)
    assign_domains(changes, domain_map)
    find_new_directories(changes, directories_before(checkout, ref, f"{start}T00:00:00")[1])

    by_window = collections.defaultdict(list)
    for change in changes:
        by_window[window_of(change)].append(change)
    measured = [window_measures(by_window[w], domain_map.names) for w in range(windows)]
    limits = {label: limit_for(statistics.median(window[label] for window in measured), label) for label in measured[0]}
    print(json.dumps({
        "basis": f"{LIMIT_OVER_USUAL}x the median {WINDOW_DAYS} days from {start} to {end} ({counted(windows, 'window')})",
        "app": {label: limits[label] for label in LOWEST_LIMITS},
        "domains": {domain: limits[domain] for domain in domain_map.names},
    }, indent=2))
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("repo")
    parser.add_argument("--sources")
    parser.add_argument("--ref", default="origin/main")
    parser.add_argument("--change", metavar="HEAD")
    parser.add_argument("--propose-limits", metavar="START..END")
    parser.add_argument("--since", default=str(datetime.date.today() - datetime.timedelta(days=DEFAULT_WINDOW_DAYS)))
    args = parser.parse_args()

    data = Path(os.environ.get("GREYBEARD_DATA") or Path.home() / ".greybeard-data")
    kb = data / "output" / "knowledge-extraction" / args.repo
    if not (kb / "domains").is_dir():
        print(f"No knowledge base for {args.repo} at {kb}.")
        return 0

    checkout = Path(args.sources) if args.sources else data / "sources" / args.repo
    if git(checkout, "rev-parse", "--verify", "--quiet", args.ref) is None:
        print(f"No {args.ref} in {checkout}.")
        return 1

    if args.change:
        if git(checkout, "rev-parse", "--verify", "--quiet", args.change) is None:
            print(f"No {args.change} in {checkout}.")
            return 1
        print_gauge(args.repo, checkout, args.ref, args.change, kb, *read_pinned_limits(data, args.repo))
        return 0
    if args.propose_limits:
        return propose_limits(checkout, args.ref, kb, args.propose_limits)

    window_start = f"{args.since}T00:00:00" if DAY_RE.fullmatch(args.since) else args.since
    everyone = read_changes(checkout, args.ref, window_start)
    changes = [c for c in everyone if "[bot]" not in c["author"]]
    if not changes:
        print(f"No changes on {args.ref} since {args.since}.")
        return 0

    _, existing_directories = directories_before(checkout, args.ref, window_start)

    matched_by = assign_domains(changes, DomainMap(kb))
    find_new_directories(changes, existing_directories)
    mark_retouches(changes)
    print_report(args.repo, args.ref, args.since, changes, len(everyone) - len(changes), matched_by)
    return 0


if __name__ == "__main__":
    sys.exit(main())
