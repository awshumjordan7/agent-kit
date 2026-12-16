#!/usr/bin/env python3
"""Fail when a diff changes an instruction file without adding a CHANGELOG.md line.

Usage: check_changelog.py --base <sha> --head <sha>

Compares `base...head` (changes on head since the merge base). Exit 1 lists the
instruction files when CHANGELOG.md gains no `- ` line; exit 1 also names each added
CHANGELOG.md line that holds a bare inbox cite `F-<n>` (no `.<h4>`), which the installer
cannot close; exit 2 when git fails; exit 0 otherwise.
Standard library only. ship-pr's verifier step uses the same instruction-file patterns.
"""

import argparse
import re
import subprocess
import sys

INSTRUCTION_PATTERNS = (
    re.compile(r"(^|/)CLAUDE(\.fragment)?\.md$"),
    re.compile(r"(^|/)AGENTS\.md$"),
    re.compile(r"(^|/)agents/[^/]+\.md$"),
    re.compile(r"(^|/)skills/.+\.md$"),
    re.compile(r"(^|/)references/[^/]+\.md$"),
)
CHANGELOG = "CHANGELOG.md"
# Copy of CITE_PATTERN in core/scripts/inbox_status.py; the two must match.
CITE_PATTERN = re.compile(r"(?<![\w-])F-(\d+)(?:\.([0-9a-f]{4}))?(?!\w)")


def git(*args: str) -> str:
    result = subprocess.run(["git", *args], capture_output=True, text=True, check=True)
    return result.stdout


def instruction_files(base: str, head: str) -> list[str]:
    names = git("diff", "--name-only", "--no-renames", f"{base}...{head}").splitlines()
    return sorted(name for name in names if any(p.search(name) for p in INSTRUCTION_PATTERNS))


def changelog_lines_added(base: str, head: str) -> list[str]:
    diff = git("diff", "--unified=0", f"{base}...{head}", "--", CHANGELOG)
    return [line[1:] for line in diff.splitlines() if line.startswith("+- ")]


def bare_cite_lines(lines: list[str]) -> list[str]:
    return [
        line
        for line in lines
        if any(match.group(2) is None for match in CITE_PATTERN.finditer(line))
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", required=True)
    parser.add_argument("--head", required=True)
    args = parser.parse_args()

    try:
        changed = instruction_files(args.base, args.head)
        added = changelog_lines_added(args.base, args.head)
    except subprocess.CalledProcessError as exc:
        print(f"git {' '.join(exc.cmd[1:])} failed: {exc.stderr.strip()}", file=sys.stderr)
        return 2

    if changed and not added:
        print(f"Instruction files changed without a {CHANGELOG} line:", file=sys.stderr)
        for name in changed:
            print(f"  {name}", file=sys.stderr)
        print(
            "Add `- <paths or area>: <reason>` under today's `## YYYY-MM-DD` heading",
            f"in {CHANGELOG}.",
            file=sys.stderr,
        )
        return 1

    bare = bare_cite_lines(added)
    if bare:
        print(f"{CHANGELOG} lines cite an inbox entry without its hash:", file=sys.stderr)
        for line in bare:
            print(f"  {line}", file=sys.stderr)
        print(
            "Cite `F-<n>.<h4>`; `python3 ~/.claude/scripts/inbox_status.py cite F-<n>` prints it.",
            file=sys.stderr,
        )
        return 1

    if changed:
        print(f"{len(changed)} instruction file(s) changed; {len(added)} changelog line(s) added.")
    else:
        print("No instruction files changed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
