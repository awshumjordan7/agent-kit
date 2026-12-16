"""Close inbox entries, list the top open issues, and print entry cites.

usage: inbox_status.py close <F-id> --status fixed|duplicate|obsolete|noise --by <text> [--of F-<m>]
       inbox_status.py list [--top N] [--out <path>]
       inbox_status.py cite <F-id>...
       inbox_status.py sync-changelog --changelog <path> [--verbose]
       inbox_status.py seed --csv <inbox-classified.csv>

The inbox is <feedback dir>/inbox.jsonl (FEEDBACK_DIR, default ~/.claude/feedback). It is
append-only, and other tools read it by line number, so these rules hold:

1. An entry's id is F-<n>, its 1-based physical line number; every line counts, including
   recurrence lines. New entries also carry "id": "F-<n>"; older entries have no id field.
2. A repeat of an entry is a recurrence line {"ts", "ref": "F-<n>", "cwd", "evidence"}
   with no "text".
3. status.jsonl in the same folder is append-only, one object per line:
   {"id": "F-<n>", "status": "open"|"fixed"|"duplicate"|"obsolete"|"noise", "ts",
   "by": <commit sha, CHANGELOG line or note>|null, "of": "F-<m>" (duplicate only)}.
   The last line for an id wins; no line means open. Bad lines and unknown statuses are
   ignored, and a missing file means every entry is open.

A cite F-<n>.<h4> is the id plus the first 4 hex digits of sha256 of line n's stored bytes
without the newline. Cites go in CHANGELOG lines only; both files keep F-<n>. This script
appends status lines only, under the same lock report_issue.py holds.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from contextlib import nullcontext
from datetime import datetime
from pathlib import Path

from report_issue import (
    INBOX_NAME,
    STATUS_NAME,
    STATUSES,
    cite,
    feedback_dir,
    is_open,
    locked,
    now_ts,
    parse_line,
    parse_ts,
    read_lines,
    read_statuses,
    ref_number,
    scan_inbox,
)

CLOSE_STATUSES = sorted(STATUSES - {"open"})
CITE_PATTERN = re.compile(r"(?<![\w-])F-(\d+)(?:\.([0-9a-f]{4}))?(?!\w)")
HALF_LIFE_DAYS = 14
BY_LIMIT = 300
SEED_BY = "inbox audit 2026-12-16"
SEED_DUPLICATE_BY = "audit 2026-12-16"


def fail(message: str) -> int:
    print(f"inbox_status.py: {message}", file=sys.stderr)
    return 1


def opening(entry: dict) -> str:
    return " ".join(entry["text"].split())[:100]


def append_status(folder: Path, records: list[dict]) -> None:
    """Append status lines; the caller holds the lock."""
    if not records:
        return
    path = folder / STATUS_NAME
    try:
        data = path.read_bytes()
    except FileNotFoundError:
        data = b""
    with path.open("ab") as file:
        if data and not data.endswith(b"\n"):
            file.write(b"\n")
        for record in records:
            file.write(json.dumps(record).encode("utf-8") + b"\n")


def status_line(n: int, status: str, by: str | None, of: int | None = None) -> dict:
    record = {"id": f"F-{n}", "status": status, "ts": now_ts(), "by": by}
    if of is not None:
        record["of"] = f"F-{of}"
    return record


def entry_number(value: str, entries: dict[int, dict]) -> int | None:
    n = ref_number(value)
    return n if n is not None and n in entries else None


def cmd_close(args: argparse.Namespace) -> int:
    folder = feedback_dir()
    folder.mkdir(parents=True, exist_ok=True)
    with locked(folder):
        entries, _ = scan_inbox(read_lines(folder / INBOX_NAME))
        statuses = read_statuses(folder / STATUS_NAME)
        n = entry_number(args.id, entries)
        if n is None:
            return fail(f"{args.id} names no inbox entry")
        of = None
        if args.status == "duplicate":
            if args.of is None:
                return fail("--status duplicate needs --of F-<m>")
            of = entry_number(args.of, entries)
            if of is None:
                return fail(f"--of {args.of} names no inbox entry")
            if of == n:
                return fail("--of cannot name the entry itself")
            if not is_open(statuses, of):
                return fail(f"--of F-{of} is not open; point at an open entry")
            children = sorted(
                record["id"]
                for record in statuses.values()
                if record["status"] == "duplicate" and record.get("of") == f"F-{n}"
            )
            if children:
                return fail(
                    f"F-{n} is the parent of duplicates {', '.join(children)}; "
                    "point those entries at the new parent first"
                )
        elif args.of is not None:
            return fail("--of is only allowed with --status duplicate")
        append_status(folder, [status_line(n, args.status, args.by, of)])
    print(f"F-{n} -> {args.status}")
    return 0


def ranked_lines(folder: Path, top: int) -> list[str]:
    lines = read_lines(folder / INBOX_NAME)
    entries, recurrences = scan_inbox(lines)
    statuses = read_statuses(folder / STATUS_NAME)
    groups: dict[int, list[int]] = {n: [n] for n in entries if is_open(statuses, n)}
    for record in statuses.values():
        if record["status"] != "duplicate":
            continue
        child = ref_number(record["id"])
        parent = ref_number(record.get("of"))
        if child in entries and parent in groups:
            groups[parent].append(child)
    now = datetime.now().astimezone()
    scored: list[tuple[float, int, int, datetime | None]] = []
    for n, members in groups.items():
        count = 0
        seen: datetime | None = None
        for member in members:
            records = [entries[member], *recurrences.get(member, [])]
            count += len(records)
            for record in records:
                ts = parse_ts(record.get("ts"))
                if ts is not None and (seen is None or ts > seen):
                    seen = ts
        if seen is None:
            score = 0.0
        else:
            days = max((now - seen).total_seconds() / 86400, 0.0)
            score = count * 0.5 ** (days / HALF_LIFE_DAYS)
        scored.append((score, n, count, seen))
    scored.sort(key=lambda item: (item[0], item[1]), reverse=True)
    out = []
    for score, n, count, seen in scored[:top]:
        entry = entries[n]
        category = entry.get("category") if isinstance(entry.get("category"), str) else "-"
        day = seen.strftime("%Y-%m-%d") if seen else "?"
        out.append(f"{cite(n, lines[n - 1])}  x{count}  last {day}  {category}  {opening(entry)}")
    return out


def cmd_list(args: argparse.Namespace) -> int:
    lines = ranked_lines(feedback_dir(), args.top)
    if args.out is None:
        for line in lines:
            print(line)
        return 0
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("".join(f"{line}\n" for line in lines), encoding="utf-8")
    return 0


def cmd_cite(args: argparse.Namespace) -> int:
    lines = read_lines(feedback_dir() / INBOX_NAME)
    entries, _ = scan_inbox(lines)
    missing = False
    for value in args.ids:
        n = entry_number(value, entries)
        if n is None:
            print(f"{value} names no inbox entry", file=sys.stderr)
            missing = True
        else:
            print(f"{cite(n, lines[n - 1])}  {opening(entries[n])}")
    return 1 if missing else 0


def all_status_lines(path: Path) -> list[dict]:
    records = []
    for raw in read_lines(path):
        record = parse_line(raw)
        if record is not None and isinstance(record.get("id"), str) and record.get("status") in STATUSES:
            records.append(record)
    return records


def cmd_sync_changelog(args: argparse.Namespace) -> int:
    try:
        changelog = args.changelog.read_text(encoding="utf-8")
    except OSError as error:
        return fail(f"cannot read {args.changelog}: {error}")
    folder = feedback_dir()
    closed = 0
    skipped: list[str] = []
    # A missing feedback folder has no entries, so there is nothing to lock or close.
    with locked(folder) if folder.is_dir() else nullcontext():
        lines = read_lines(folder / INBOX_NAME)
        entries, _ = scan_inbox(lines)
        history = all_status_lines(folder / STATUS_NAME)
        statuses = read_statuses(folder / STATUS_NAME)
        new_records: list[dict] = []
        for changelog_line in changelog.splitlines():
            by = changelog_line.strip()[:BY_LIMIT]
            for match in CITE_PATTERN.finditer(changelog_line):
                n, h4 = int(match.group(1)), match.group(2)
                if h4 is None:
                    skipped.append(f"{match.group(0)}: bare id with no hash")
                    continue
                if n not in entries:
                    skipped.append(f"{match.group(0)}: names no inbox entry")
                    continue
                if cite(n, lines[n - 1]) != match.group(0):
                    skipped.append(f"{match.group(0)}: hash does not match line {n}")
                    continue
                if not is_open(statuses, n):
                    continue
                done = any(
                    record["id"] == f"F-{n}" and record["status"] == "fixed" and record.get("by") == by
                    for record in history
                )
                if done:
                    continue
                record = status_line(n, "fixed", by)
                new_records.append(record)
                history.append(record)
                statuses[record["id"]] = record
                closed += 1
        if new_records:
            append_status(folder, new_records)
    print(f"inbox: closed {closed}, skipped {len(skipped)} cites that do not match this inbox")
    if args.verbose:
        for reason in skipped:
            print(f"  skipped {reason}")
    return 0


def same_ts(a: object, b: object) -> bool:
    if a == b:
        return True
    left, right = parse_ts(a), parse_ts(b)
    return left is not None and left == right


def audit_number(value: str) -> int:
    return int(value.strip().lstrip("Ll"))


def cmd_seed(args: argparse.Namespace) -> int:
    try:
        with args.csv.open(newline="", encoding="utf-8") as file:
            rows = list(csv.DictReader(file))
    except OSError as error:
        return fail(f"cannot read {args.csv}: {error}")
    folder = feedback_dir()
    folder.mkdir(parents=True, exist_ok=True)
    with locked(folder):
        entries, recurrences = scan_inbox(read_lines(folder / INBOX_NAME))
        statuses = read_statuses(folder / STATUS_NAME)
        planned: list[tuple[int, str, str, int | None]] = []
        for row in rows:
            try:
                n = audit_number(row["id"])
            except (KeyError, ValueError):
                return fail(f"row {row.get('id')!r}: id is not L<number>; nothing written")
            if n not in entries:
                return fail(f"row {row['id']}: line {n} is not an inbox entry; nothing written")
            if not same_ts(entries[n].get("ts"), row.get("ts")):
                return fail(
                    f"row {row['id']}: ts {row.get('ts')} differs from line {n} "
                    f"({entries[n].get('ts')}); nothing written"
                )
            status = row.get("class")
            note = row.get("note") or ""
            if status == "open":
                continue
            if status not in STATUSES:
                return fail(f"row {row['id']}: unknown class {status!r}; nothing written")
            if f"F-{n}" in statuses:
                continue
            if status == "duplicate":
                parent = re.search(r"repeat of L(\d+)", note)
                if parent is None:
                    return fail(f"row {row['id']}: duplicate note names no 'repeat of L###'; nothing written")
                of = int(parent.group(1))
                if of not in entries:
                    return fail(f"row {row['id']}: repeat of line {of}, which is not an entry; nothing written")
                planned.append((n, status, SEED_DUPLICATE_BY, of))
            else:
                planned.append((n, status, f"{SEED_BY}: {note}", None))
        append_status(folder, [status_line(n, status, by, of) for n, status, by, of in planned])
    counts: dict[str, int] = {}
    for _, status, _, _ in planned:
        counts[status] = counts.get(status, 0) + 1
    summary = ", ".join(f"{status} {counts[status]}" for status in sorted(counts)) or "none"
    print(f"seed: wrote {len(planned)} status lines ({summary})")
    with_recurrences = [f"F-{n}" for n, _, _, _ in planned if recurrences.get(n)]
    if with_recurrences:
        print(f"closed entries with recurrence lines: {', '.join(with_recurrences)}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="inbox_status.py")
    commands = parser.add_subparsers(dest="command", required=True)

    close = commands.add_parser("close", help="close an inbox entry")
    close.add_argument("id")
    close.add_argument("--status", required=True, choices=CLOSE_STATUSES)
    close.add_argument("--by", required=True)
    close.add_argument("--of")
    close.set_defaults(run=cmd_close)

    listing = commands.add_parser("list", help="list the top open issues")
    listing.add_argument("--top", type=int, default=15)
    listing.add_argument("--out", type=Path)
    listing.set_defaults(run=cmd_list)

    cites = commands.add_parser("cite", help="print entry cites")
    cites.add_argument("ids", nargs="+")
    cites.set_defaults(run=cmd_cite)

    sync = commands.add_parser("sync-changelog", help="close entries a CHANGELOG cites")
    sync.add_argument("--changelog", required=True, type=Path)
    sync.add_argument("--verbose", action="store_true")
    sync.set_defaults(run=cmd_sync_changelog)

    seed = commands.add_parser("seed", help="seed status.jsonl from the 2026-12-16 audit")
    seed.add_argument("--csv", required=True, type=Path)
    seed.set_defaults(run=cmd_seed)

    args = parser.parse_args(argv)
    return args.run(args)


if __name__ == "__main__":
    raise SystemExit(main())
