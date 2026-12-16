#!/usr/bin/env bash
# Assemble a bounded plan-review prompt from a plan, investigation, and cited excerpts.
# Usage: build-plan-review-prompt.sh --run-dir <runDir> --repo-dir <repo> [--recon <file>]
#        [--repo-name <name>] [--checks <file>] [--max-excerpt-kb 240] [--context-lines 40] [--short]
#        [--rulings <file>]... [--unit <phase-id>]
# The excerpt pack is capped at 240 KB by default. The plan's own file:line references go first, then
# the recon's; ranges of one file are merged, and references left out are listed at the end of the pack.
# --short reviews a short plan: the short template, excerpts from plan.md only (recon.md is ignored),
# a 20 KB excerpt cap unless --max-excerpt-kb is passed, and no RECON or CODE STANDARDS section.
# --rulings (repeatable) fills PRIOR RULINGS with points the plan author already ruled on; a relative
# path resolves against the run dir. --unit reviews one phase of plan.md: other phase bodies are
# omitted, and the files are plan-review-prompt-<id>.md, excerpts-<id>.md and plan-review-<id>.md.
# Prints CODEX_LIMIT_ACTIVE when a Codex usage-limit marker for this CODEX_HOME is active, and still
# builds the prompt.

set -euo pipefail

RUN_DIR="" REPO_DIR="" REPO_NAME="" RECON_FILE="" CHECKS_FILE="" MAX_KB=240 CONTEXT=40 SHORT=0 MAX_KB_SET=0
UNIT="" RULINGS=""
while [ $# -gt 0 ]; do
    case "$1" in
        --run-dir) RUN_DIR="$2"; shift 2 ;;
        --repo-dir) REPO_DIR="$2"; shift 2 ;;
        --repo-name) REPO_NAME="$2"; shift 2 ;;
        --recon) RECON_FILE="$2"; shift 2 ;;
        --checks) CHECKS_FILE="$2"; shift 2 ;;
        --max-excerpt-kb) MAX_KB="$2"; MAX_KB_SET=1; shift 2 ;;
        --context-lines) CONTEXT="$2"; shift 2 ;;
        --short) SHORT=1; shift ;;
        --unit) UNIT="$2"; shift 2 ;;
        # Newline-joined, so no bash array is expanded under set -u.
        --rulings) RULINGS="${RULINGS}$2"$'\n'; shift 2 ;;
        *) echo "error: unknown flag: $1" >&2; exit 64 ;;
    esac
done
[ -n "$RUN_DIR" ] && [ -n "$REPO_DIR" ] || {
    echo "usage: build-plan-review-prompt.sh --run-dir <d> --repo-dir <r> [--recon <f>] [--max-excerpt-kb 240] [--short] [--rulings <f>]... [--unit <phase-id>]" >&2
    exit 64
}
[ -f "$RUN_DIR/plan.md" ] || { echo "error: $RUN_DIR/plan.md not found" >&2; exit 64; }
if [ "$SHORT" -eq 1 ] && [ -n "$UNIT" ]; then
    echo "error: --unit cannot be used with --short" >&2
    exit 64
fi
if [ "$SHORT" -eq 1 ]; then
    # A short plan has no recon; its own file:line references give the excerpts.
    RECON_FILE="$RUN_DIR/plan.md"
    [ "$MAX_KB_SET" -eq 1 ] || MAX_KB=20
elif [ -z "$RECON_FILE" ]; then
    # A plan written outside forge has no recon; its own file:line references give the excerpts.
    RECON_FILE="$RUN_DIR/recon.md"
    [ -f "$RECON_FILE" ] || RECON_FILE="$RUN_DIR/plan.md"
elif [[ "$RECON_FILE" != /* ]] && [ -f "$RUN_DIR/$RECON_FILE" ]; then
    RECON_FILE="$RUN_DIR/$RECON_FILE"
fi
[ -f "$RECON_FILE" ] || { echo "error: investigation file not found: $RECON_FILE" >&2; exit 64; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TEMPLATE="$SKILL_DIR/references/plan-review-prompt.md"
STANDARDS="$SKILL_DIR/references/code-standards.md"
# The short template has no RECON or STANDARDS token, so neither section is written.
[ "$SHORT" -eq 0 ] || TEMPLATE="$SKILL_DIR/references/plan-review-prompt-short.md"
REPO_NAME="${REPO_NAME:-$(basename "$REPO_DIR")}"
STATE_DIR="${FORGE_CODEX_STATE_DIR:-$SKILL_DIR/.state}"

python3 - "$RUN_DIR" "$REPO_DIR" "$REPO_NAME" "$RECON_FILE" "$CHECKS_FILE" "$MAX_KB" "$CONTEXT" \
    "$SHORT" "$UNIT" "$RULINGS" "$TEMPLATE" "$STANDARDS" "$STATE_DIR" "$SCRIPT_DIR" <<'PY'
import json
import os
import re
import subprocess
import sys
import time

(run_dir, repo_dir, repo_name, recon_file, checks_file, max_kb, context, short, unit, rulings_arg,
 template_file, standards_file, state_dir, script_dir) = sys.argv[1:15]
short = short == "1"
try:
    max_kb = int(max_kb)
    context = int(context)
except ValueError:
    print("error: --max-excerpt-kb and --context-lines take whole numbers", file=sys.stderr)
    sys.exit(64)

LINE_CAP = 120
RULINGS_CAP = 40 * 1024
plan_file = os.path.join(run_dir, "plan.md")


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


plan_text = read(plan_file)
recon_is_plan = os.path.realpath(recon_file) == os.path.realpath(plan_file)

# --rulings: a relative path resolves against the run dir only.
rulings_parts = []
for name in [item for item in rulings_arg.split("\n") if item]:
    path = name if os.path.isabs(name) else os.path.join(run_dir, name)
    if not os.path.isfile(path):
        print(f"error: rulings file not found: {path}", file=sys.stderr)
        sys.exit(64)
    rulings_parts.append(f"#### {os.path.basename(path)}\n{read(path).strip()}")
if rulings_parts:
    rulings = "\n\n".join(rulings_parts)
    encoded = rulings.encode("utf-8")
    if len(encoded) > RULINGS_CAP:
        rulings = encoded[:RULINGS_CAP].decode("utf-8", errors="ignore").rstrip()
        rulings += "\n(rulings cut at 40 KB)"
else:
    rulings = "(none: first review round)"

# --unit: reuse forge's phase parser so fenced examples are skipped and ids match run_context.
reviewed_plan = plan_text
scope_line = ""
if unit:
    sys.path.insert(0, script_dir)
    from run_context import _FENCE_LINE, _PHASE_HEADING, _PHASES_LINE, _TOP_HEADING_LINE, _plan_phases

    phases, error = _plan_phases(plan_text)
    if error:
        print(f"error: {error}", file=sys.stderr)
        sys.exit(64)
    ids = [phase["id"] for phase in phases]
    if unit not in ids:
        print(f"error: unknown --unit {unit}; phases found: {', '.join(ids) or 'none'}", file=sys.stderr)
        sys.exit(64)
    lines = re.split(r"\r?\n", plan_text)
    start = next(index for index, line in enumerate(lines) if _PHASES_LINE.match(line))
    kept = lines[: start + 1]
    fenced = False
    in_phases = True
    current = None
    for line in lines[start + 1 :]:
        if in_phases:
            if _FENCE_LINE.match(line):
                fenced = not fenced
            elif not fenced and _TOP_HEADING_LINE.match(line):
                in_phases, current = False, None
            elif not fenced and _PHASE_HEADING.match(line):
                current = _PHASE_HEADING.match(line).group(1)
                kept.append(line)
                if current != unit:
                    kept += ["", f"(Phase {current} is reviewed in its own unit; body omitted.)", ""]
                continue
            if current is not None and current != unit:
                continue
        kept.append(line)
    reviewed_plan = "\n".join(kept)
    title = next(phase["title"] for phase in phases if phase["id"] == unit)
    scope_line = (
        f"Review unit: Phase {unit} ({title}), one of {len(ids)} phases ({', '.join(ids)}). "
        "Review this phase in full, against the plan sections outside ## Phases. Other phase bodies "
        "are omitted; report a contradiction between this phase and the rest of the plan as a finding."
    )

# Finding refs. A full ref is path.ext:N or path.ext:A-B, optionally followed by a comma list of
# more ranges. A bare :N or :A-B attaches to the last path named earlier in its section that has a
# "/" or a line range; a bare cite must start a line or follow "(", whitespace or ",", so JSON such
# as "key":0 is not a cite. In the comma list a lone number must end the item (", 2 call sites" is prose).
RANGE = r"[0-9]+(?:-[0-9]+)?"
MORE_ITEM = r"(?:[0-9]+-[0-9]+(?![0-9])|[0-9]+(?=[,);\].]|$))"
TOKEN = re.compile(
    rf"(?P<path>[A-Za-z0-9_./-]+\.[A-Za-z]{{1,5}})(?![A-Za-z])"
    rf"(?::(?P<range>{RANGE})(?![0-9])(?P<more>(?:,[ \t]*{MORE_ITEM})*))?"
    rf"|(?:^|(?<=[(\s,])):(?P<bare>{RANGE})(?![0-9])",
    re.MULTILINE,
)
HEADING = re.compile(r"^#{1,6}\s", re.MULTILINE)


def find_refs(text):
    # Also returns every path token that contains "/", with or without a line range.
    refs, unattached, named = [], 0, []
    bounds = [match.start() for match in HEADING.finditer(text)]
    for begin, end in zip([0] + bounds, bounds + [len(text)]):
        last_path = None
        for match in TOKEN.finditer(text[begin:end]):
            if match.group("path"):
                path = match.group("path")
                if path.startswith("./"):
                    path = path[2:]
                if "/" in path:
                    named.append(path)
                if match.group("range"):
                    last_path = path
                    refs.append((path, match.group("range")))
                    refs += [(path, item.strip()) for item in match.group("more").split(",") if item.strip()]
                elif "/" in path:
                    last_path = path
            elif int(match.group("bare").split("-")[0]) == 0:
                continue
            elif last_path:
                refs.append((last_path, match.group("bare")))
            else:
                unattached += 1
    return refs, unattached, named


plan_refs, unattached, _ = find_refs(reviewed_plan)
recon_refs = []
if not short and not (unit and recon_is_plan):
    recon_refs, recon_unattached, _ = find_refs(read(recon_file))
    if not unit and not recon_is_plan:
        unattached += recon_unattached


def dedupe(refs, seen):
    out = []
    for ref in refs:
        if ref not in seen:
            seen.add(ref)
            out.append(ref)
    return out


seen = set()
plan_refs = dedupe(plan_refs, seen)
recon_refs = dedupe(recon_refs, seen)

resolved_cache = {}
repo_files = None
ambiguous = {}
resolved_by_name = {}


def inside(name):
    full = os.path.realpath(os.path.join(repo_dir, name))
    return full.startswith(os.path.realpath(repo_dir) + os.sep) and os.path.isfile(full)


def canonical(name):
    # One key per file, so an absolute cite and its relative spelling share one excerpt.
    return os.path.relpath(os.path.realpath(os.path.join(repo_dir, name)), os.path.realpath(repo_dir))


# Files the plan or recon names by full path anywhere, even outside this unit, so a bare
# filename that matches several repo files can resolve to the one named in full.
named_files = set()
for text in [plan_text] + ([] if recon_is_plan else [read(recon_file)]):
    named_files.update(canonical(name) for name in find_refs(text)[2] if inside(name))


def list_repo_files():
    # Tracked files only, so copies under ignored dirs (.workflow/, worktrees) do not make a
    # bare filename ambiguous. Outside git, walk the tree and skip dot dirs and node_modules.
    global repo_files
    if repo_files is None:
        try:
            listed = subprocess.run(["git", "-C", repo_dir, "ls-files", "-z"], capture_output=True, check=True)
            repo_files = [name for name in listed.stdout.decode("utf-8", errors="replace").split("\0") if name]
        except (OSError, subprocess.CalledProcessError):
            repo_files = []
            for root, dirs, files in os.walk(repo_dir):
                dirs[:] = [name for name in dirs if not name.startswith(".") and name != "node_modules"]
                repo_files += [os.path.relpath(os.path.join(root, name), repo_dir) for name in files]
    return repo_files


def resolve_path(path):
    # An exact repo path, else the one repo file whose path ends with /<path>. The result must stay
    # inside the repo once symlinks and .. are resolved, because the file is inlined into a prompt
    # sent to another model; an absolute path would bypass repo_dir.
    if path in resolved_cache:
        return resolved_cache[path]
    result = None
    if inside(path):
        result = path
    else:
        matches = [name for name in list_repo_files() if name == path or name.endswith("/" + path)]
        if len(matches) == 1 and inside(matches[0]):
            result = matches[0]
        elif len(matches) > 1:
            named = sorted({canonical(name) for name in matches if inside(name)} & named_files)
            if len(named) == 1:
                result = named[0]
                resolved_by_name[path] = result
            else:
                ambiguous[path] = named if len(named) > 1 else sorted(matches)
    if result is not None:
        result = canonical(result)
    resolved_cache[path] = result
    return result


file_lines = {}


def lines_of(path):
    if path not in file_lines:
        text = read(os.path.join(repo_dir, path))
        lines = text.split("\n")
        if lines and lines[-1] == "":
            lines.pop()
        file_lines[path] = lines
    return file_lines[path]


not_found = []
ambiguous_refs = []
over_cap = []


def ranges_for(refs):
    # Returns {path: [(start, end, order)]} for refs that resolve to a valid range.
    by_file = {}
    for order, (raw, rng) in enumerate(refs):
        path = resolve_path(raw)
        if path is None:
            (ambiguous_refs if raw in ambiguous else not_found).append(f"{raw}:{rng}")
            continue
        total = len(lines_of(path))
        if "-" in rng:
            start, end = (int(part) for part in rng.split("-", 1))
        else:
            start = int(rng)
            end = start + context
        start = max(start, 1)
        if start > total or start > end:
            not_found.append(f"{raw}:{rng}")
            continue
        end = min(end, total)
        if end - start + 1 > LINE_CAP:
            over_cap.append(f"{path}:{start + LINE_CAP}-{end} (over {LINE_CAP} lines)")
            end = start + LINE_CAP - 1
        by_file.setdefault(path, []).append((start, end, order))
    return by_file


def pieces_for(by_file):
    # Merge ranges of one file that overlap or touch, then split merged ranges into 120-line pieces.
    pieces = []
    for path, ranges in by_file.items():
        merged = []
        for start, end, order in sorted(ranges):
            if merged and start <= merged[-1][1] + 1:
                merged[-1][1] = max(merged[-1][1], end)
            else:
                merged.append([start, end])
        for start, end in merged:
            for piece_start in range(start, end + 1, LINE_CAP):
                piece_end = min(piece_start + LINE_CAP - 1, end)
                order = min(o for s, e, o in ranges if s <= piece_end and e >= piece_start)
                pieces.append((order, path, piece_start, piece_end))
    pieces.sort()
    return pieces


plan_pieces = pieces_for(ranges_for(plan_refs + ([] if unit else recon_refs)))
unit_skipped = []
if unit and recon_refs:
    covered = {(path, start, end) for _, path, start, end in plan_pieces}
    for _, path, start, end in pieces_for(ranges_for(recon_refs)):
        if not any(p == path and s <= start and end <= e for p, s, e in covered):
            unit_skipped.append(f"{path}:{start}-{end}")


def render(path, start, end):
    body = "\n".join(f"{number:>5}  {line}" for number, line in
                     enumerate(lines_of(path)[start - 1 : end], start))
    return f"### {path}:{start}-{end}\n```\n{body}\n```\n"


budget = max_kb * 1024
written = 0
chunks, skipped = [], []
for _, path, start, end in plan_pieces:
    chunk = render(path, start, end)
    size = len(chunk.encode("utf-8"))
    if written + size > budget:
        skipped.append(f"{path}:{start}-{end}")
        continue
    chunks.append(chunk)
    written += size

tail = []
if skipped:
    tail.append(f"Not inlined (excerpt budget {max_kb} KB): {', '.join(skipped)}")
if over_cap:
    tail.append(f"Not inlined: {', '.join(dict.fromkeys(over_cap))}")
if unit_skipped:
    tail.append(f"Not inlined (outside this unit): {', '.join(unit_skipped)}")
if not_found:
    tail.append(f"Not found: {', '.join(not_found)}")
if ambiguous_refs:
    def candidates(raw):
        names = ambiguous[raw]
        shown = ", ".join(names[:3]) + (f", +{len(names) - 3} more" if len(names) > 3 else "")
        return f"({shown})"
    listed = [f"{ref} {candidates(ref.rsplit(':', 1)[0])}" for ref in dict.fromkeys(ambiguous_refs)]
    tail.append(f"Ambiguous (several files match; cite the full path): {', '.join(listed)}")
if resolved_by_name:
    listed = [f"{name} -> {path}" for name, path in resolved_by_name.items()]
    tail.append(f"Resolved by full path: {', '.join(listed)}")
if unattached:
    tail.append(f"Unattached cites: {unattached}")
if not chunks and not tail:
    excerpts = "(no file:line references found in the investigation)\n"
else:
    excerpts = "\n".join(chunks) + ("\n" if chunks and tail else "") + "".join(line + "\n" for line in tail)

suffix = f"-{unit}" if unit else ""
excerpts_file = os.path.join(run_dir, f"excerpts{suffix}.md")
out_file = os.path.join(run_dir, f"plan-review-prompt{suffix}.md")
review_out = os.path.join(run_dir, f"plan-review{suffix}.md")
stale_prompt = os.path.join(run_dir, "plan-review-prompt.md")
if unit and os.path.isfile(stale_prompt):
    print(f"warn: {stale_prompt} is not this unit's prompt; send the PLAN_REVIEW_PROMPT path below "
          f"(plan-review-prompt-{unit}.md)", file=sys.stderr)
with open(excerpts_file, "w", encoding="utf-8") as handle:
    handle.write(excerpts)

if checks_file and os.path.isfile(checks_file) and os.path.getsize(checks_file) > 0:
    checks = read(checks_file).strip()
elif short:
    checks = "(none)"
else:
    checks = "(no additional checks; verify the plan's phases and public API contract against the investigation)"
if scope_line:
    checks = f"{scope_line}\n{checks}"

if unit and recon_is_plan:
    recon = "(no separate recon; the plan above is the investigation)"
else:
    recon = read(recon_file).strip()

values = {
    "REPO": repo_name,
    "REPO_DIR": repo_dir,
    "CHECKS": checks,
    "OUT_PATH": review_out,
    "PLAN": reviewed_plan.strip(),
    "RECON": recon,
    "EXCERPTS": excerpts.strip(),
    "STANDARDS": read(standards_file).strip(),
    "PRIOR_RULINGS": rulings,
}
# One pass over the template only: a token inside an inserted value stays literal.
text = re.sub(r"\{\{([A-Z_]+)\}\}", lambda match: values.get(match.group(1), match.group(0)),
              read(template_file).strip())
with open(out_file, "w", encoding="utf-8") as handle:
    handle.write(text + "\n")

marker = os.path.join(state_dir, "usage-limit.json")
if os.path.isfile(marker):
    try:
        with open(marker, encoding="utf-8") as handle:
            data = json.load(handle)
        codex_home = os.environ.get("CODEX_HOME") or f"{os.environ.get('HOME', '')}/.codex"
        if data.get("codex_home") == codex_home and int(data.get("reset_epoch", 0)) > time.time():
            print(f"CODEX_LIMIT_ACTIVE until={data.get('reset_at', '')} marker={marker}")
    except (OSError, ValueError, TypeError, AttributeError):
        pass

print(
    f"PLAN_REVIEW_PROMPT {out_file} bytes={os.path.getsize(out_file)} "
    f"excerpts_bytes={os.path.getsize(excerpts_file)} refs={len(chunks)} omitted={len(skipped)}"
)
PY
