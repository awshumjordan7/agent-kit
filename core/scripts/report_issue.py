"""File an issue in the feedback inbox, or record it as a repeat of an open entry.

usage: report_issue.py [--session <name>] [--new] <category> "<text>" [evidence-path]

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

The script prints a cite F-<n>.<h4>: the id plus the first 4 hex digits of sha256 of the
line's stored bytes without the newline. Cites go in CHANGELOG lines only; the files keep
F-<n>. A text that matches an open entry last seen within 30 days is recorded as a
recurrence of it; --new always files a new entry.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import datetime, timedelta
from pathlib import Path

if sys.platform == "win32":
    import msvcrt
else:
    import fcntl

CATEGORIES = {"bug", "inconvenience", "redundancy", "cost", "flag", "suggestion"}
STATUSES = {"open", "fixed", "duplicate", "obsolete", "noise"}
INBOX_NAME = "inbox.jsonl"
STATUS_NAME = "status.jsonl"
LOCK_NAME = ".inbox.lock"
POOL_DAYS = 30
MATCH_CHARS = 200
MATCH_THRESHOLD = 0.25
TOKEN_PATTERN = re.compile(r"[a-z0-9_./-]+")


def feedback_dir() -> Path:
    return Path(os.environ.get("FEEDBACK_DIR", "~/.claude/feedback")).expanduser()


def now_ts() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


@contextmanager
def locked(folder: Path) -> Iterator[None]:
    """Hold an exclusive lock on <folder>/.inbox.lock for every read-and-append."""
    with (folder / LOCK_NAME).open("a") as handle:
        if sys.platform == "win32":
            # Locks byte 0; LK_LOCK retries once a second and raises OSError after 10 tries.
            handle.seek(0)
            msvcrt.locking(handle.fileno(), msvcrt.LK_LOCK, 1)
            try:
                yield
            finally:
                handle.seek(0)
                msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)
            return
        fcntl.flock(handle, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)


def read_lines(path: Path) -> list[bytes]:
    """Return each stored line's bytes without its 0x0a; line n is index n - 1."""
    try:
        return split_lines(path.read_bytes())
    except FileNotFoundError:
        return []


def split_lines(data: bytes) -> list[bytes]:
    if not data:
        return []
    lines = data.split(b"\n")
    if data.endswith(b"\n"):
        lines.pop()
    return lines


def parse_line(raw: bytes) -> dict | None:
    try:
        value = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    return value if isinstance(value, dict) else None


def cite(n: int, raw: bytes) -> str:
    return f"F-{n}.{hashlib.sha256(raw).hexdigest()[:4]}"


def parse_ts(value: object) -> datetime | None:
    if not isinstance(value, str):
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else parsed.astimezone()


def ref_number(value: object) -> int | None:
    """Return n for a string "F-<n>", else None."""
    if isinstance(value, str):
        match = re.fullmatch(r"F-(\d+)", value)
        if match:
            return int(match.group(1))
    return None


def scan_inbox(lines: list[bytes]) -> tuple[dict[int, dict], dict[int, list[dict]]]:
    """Split inbox lines into entries by line number and recurrence lines by the number they ref."""
    entries: dict[int, dict] = {}
    recurrences: dict[int, list[dict]] = {}
    for n, raw in enumerate(lines, start=1):
        record = parse_line(raw)
        if record is None:
            continue
        if isinstance(record.get("text"), str):
            entries[n] = record
            continue
        ref = ref_number(record.get("ref"))
        if ref is not None:
            recurrences.setdefault(ref, []).append(record)
    return entries, recurrences


def read_statuses(path: Path) -> dict[str, dict]:
    """Return the last valid status line per id."""
    statuses: dict[str, dict] = {}
    for raw in read_lines(path):
        record = parse_line(raw)
        if record is None or not isinstance(record.get("id"), str):
            continue
        if record.get("status") not in STATUSES:
            continue
        statuses[record["id"]] = record
    return statuses


def is_open(statuses: dict[str, dict], n: int) -> bool:
    record = statuses.get(f"F-{n}")
    return record is None or record["status"] == "open"


def last_seen(entry: dict, recurrences: list[dict]) -> datetime | None:
    """Newest ts of the entry and its recurrences; None when the entry's own ts does not parse."""
    seen = parse_ts(entry.get("ts"))
    if seen is None:
        return None
    for record in recurrences:
        ts = parse_ts(record.get("ts"))
        if ts is not None and ts > seen:
            seen = ts
    return seen


def tokens(text: str) -> set[str]:
    return {token for token in TOKEN_PATTERN.findall(text[:MATCH_CHARS].lower()) if len(token) >= 3}


def find_match(text: str, lines: list[bytes], statuses: dict[str, dict]) -> int | None:
    """Return the line number of the open entry seen within 30 days that best matches text."""
    wanted = tokens(text)
    if not wanted:
        return None
    entries, recurrences = scan_inbox(lines)
    cutoff = datetime.now().astimezone() - timedelta(days=POOL_DAYS)
    best: tuple[float, int] | None = None
    for n, entry in entries.items():
        if not is_open(statuses, n):
            continue
        seen = last_seen(entry, recurrences.get(n, []))
        if seen is None or seen < cutoff:
            continue
        theirs = tokens(entry["text"])
        if not theirs:
            continue
        score = len(wanted & theirs) / len(wanted | theirs)
        if score >= MATCH_THRESHOLD and (best is None or (score, n) > best):
            best = (score, n)
    return best[1] if best else None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="report_issue.py")
    parser.add_argument("--session")
    parser.add_argument("--new", action="store_true", help="always file a new entry")
    parser.add_argument("command")
    parser.add_argument("values", nargs="*")
    args = parser.parse_args(argv)
    if args.command not in CATEGORIES or not 1 <= len(args.values) <= 2:
        parser.print_usage(sys.stderr)
        return 64

    folder = feedback_dir()
    folder.mkdir(parents=True, exist_ok=True)
    inbox = folder / INBOX_NAME
    text = args.values[0]
    evidence = args.values[1] if len(args.values) == 2 else None

    with locked(folder):
        try:
            data = inbox.read_bytes()
        except FileNotFoundError:
            data = b""
        lines = split_lines(data)
        matched = None if args.new else find_match(text, lines, read_statuses(folder / STATUS_NAME))
        n = len(lines) + 1
        if matched is not None:
            record = {"ts": now_ts(), "ref": f"F-{matched}", "cwd": str(Path.cwd()), "evidence": evidence}
        else:
            record = {
                "id": f"F-{n}",
                "ts": now_ts(),
                "session": args.session or os.environ.get("CLAUDE_SESSION_NAME", "unknown"),
                "cwd": str(Path.cwd()),
                "category": args.command,
                "text": text,
                "evidence": evidence,
            }
        line = json.dumps(record).encode("utf-8")
        with inbox.open("ab") as file:
            if data and not data.endswith(b"\n"):
                file.write(b"\n")
            file.write(line + b"\n")

    if matched is not None:
        matched_raw = lines[matched - 1]
        matched_cite = cite(matched, matched_raw)
        opening = " ".join(parse_line(matched_raw)["text"].split())[:100]
        print(f"recorded as a recurrence of {matched_cite}")
        print(f"{matched_cite}: {opening}. If this is a different issue, file it again with --new.")
    else:
        print(f"filed {cite(n, line)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
