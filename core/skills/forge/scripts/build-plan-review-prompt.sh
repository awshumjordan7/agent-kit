#!/usr/bin/env bash
# Assemble a bounded plan-review prompt from a plan, investigation, and cited excerpts.
# Usage: build-plan-review-prompt.sh --run-dir <runDir> --repo-dir <repo> [--recon <file>]
#        [--repo-name <name>] [--checks <file>] [--max-excerpt-kb 240] [--context-lines 40] [--short]
#        [--rulings <file>]... [--unit <phase-id>] [--full] [--redo] [--extra-round "<the user's words>"]
#        [--since <file>] [--big-plan-ok "<the user's words>"]
# The excerpt pack is capped at 240 KB by default. The plan's own file:line references go first, then
# the recon's; ranges of one file are merged, and references left out are listed at the end of the pack.
# --short reviews a short plan: the short template, excerpts from plan.md only (recon.md is ignored),
# a 20 KB excerpt cap unless --max-excerpt-kb is passed, no RECON or CODE STANDARDS section, and no
# round tracking.
# Rounds: each build of a changed plan is a round, tracked per key (the --unit id, else "plan") in
# <runDir>/plan-review-rounds[-<unit>].json, with the reviewed text saved as plan.reviewed-r<N>[-<unit>].md.
# The caller writes plan-review-rulings-r<N>[-<unit>].md after folding round N; a round counts once that
# file exists. Round 1 reviews the whole plan; later rounds send only the changes since the last folded
# round (plan-review-prompt-delta.md), unless --full is passed or the change is larger than the plan.
# Every earlier rulings file goes into PRIOR RULINGS; --rulings (repeatable) adds files after them, and a
# relative path resolves against the run dir. Rounds past thresholds.planReviewRounds (default 2) exit 67
# unless --extra-round passes the user's words. --redo rebuilds the last round after a plan edit when its
# review was never sent. --since <file> adopts a plan reviewed before round tracking (needs --rulings).
# --unit reviews one phase of plan.md: other phase bodies are omitted, and outside ## Phases so are blocks
# under another phase's bold **Phase <id> ...** label line and table rows whose first cell names another
# phase. The prompt and excerpts are plan-review-prompt-<id>.md and excerpts-<id>.md.
# Exit 68 (nothing written) unless --big-plan-ok passes the user's words: plan.md over 80 KB on disk
# (PLAN_TOO_LARGE), a new round with --unit (UNIT_NEEDS_OK), or a reviewed text more than 25% larger
# than the last folded round's (PLAN_GREW). --short builds skip these checks.
# Rounds 2 and later run at high effort (or the configured plan-review effort when lower): START gets
# --effort and PLAN_REVIEWERS gets claude_effort=.
# Prints CODEX_LIMIT_ACTIVE when a Codex usage-limit marker for this CODEX_HOME is active, then
# PLAN_REVIEW_ROUND (not for --short), PLAN_REVIEWERS, START and WATCH when Codex reviews, and
# PLAN_REVIEW_PROMPT.

set -euo pipefail

RUN_DIR="" REPO_DIR="" REPO_NAME="" RECON_FILE="" CHECKS_FILE="" MAX_KB=240 CONTEXT=40 SHORT=0 MAX_KB_SET=0
UNIT="" RULINGS="" FULL=0 REDO=0 EXTRA_ROUND="" EXTRA_SET=0 SINCE="" BIG_OK="" BIG_SET=0
while [ $# -gt 0 ]; do
    case "$1" in
        --run-dir|--repo-dir|--repo-name|--recon|--checks|--max-excerpt-kb|--context-lines|--unit|--rulings|--extra-round|--since|--big-plan-ok)
            if [ $# -lt 2 ] || [ -z "$2" ] || [[ "$2" == --* ]]; then
                echo "error: $1 needs a value" >&2
                exit 64
            fi ;;
    esac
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
        --full) FULL=1; shift ;;
        --redo) REDO=1; shift ;;
        --extra-round) EXTRA_ROUND="$2"; EXTRA_SET=1; shift 2 ;;
        --since) SINCE="$2"; shift 2 ;;
        --big-plan-ok) BIG_OK="$2"; BIG_SET=1; shift 2 ;;
        *) echo "error: unknown flag: $1" >&2; exit 64 ;;
    esac
done
[ -n "$RUN_DIR" ] && [ -n "$REPO_DIR" ] || {
    echo "usage: build-plan-review-prompt.sh --run-dir <d> --repo-dir <r> [--recon <f>] [--max-excerpt-kb 240] [--short] [--rulings <f>]... [--unit <phase-id>] [--full] [--redo] [--extra-round \"<the user's words>\"] [--since <f>] [--big-plan-ok \"<the user's words>\"]" >&2
    exit 64
}
[ -f "$RUN_DIR/plan.md" ] || { echo "error: $RUN_DIR/plan.md not found" >&2; exit 64; }
if [ "$EXTRA_SET" -eq 1 ] && [ -z "${EXTRA_ROUND//[[:space:]]/}" ]; then
    echo "error: --extra-round needs the user's words" >&2
    exit 64
fi
if [ "$BIG_SET" -eq 1 ] && [ -z "${BIG_OK//[[:space:]]/}" ]; then
    echo "error: --big-plan-ok needs the user's words" >&2
    exit 64
fi
if [ "$SHORT" -eq 1 ] && [ -n "$UNIT" ]; then
    echo "error: --unit cannot be used with --short" >&2
    exit 64
fi
if [ "$SHORT" -eq 1 ] && { [ "$FULL" -eq 1 ] || [ "$REDO" -eq 1 ] || [ "$EXTRA_SET" -eq 1 ] || [ "$BIG_SET" -eq 1 ] || [ -n "$SINCE" ]; }; then
    echo "error: --full, --redo, --extra-round, --big-plan-ok and --since cannot be used with --short (a short plan has no rounds)" >&2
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
DELTA_TEMPLATE="$SKILL_DIR/references/plan-review-prompt-delta.md"
STANDARDS="$SKILL_DIR/references/code-standards.md"
# The short template has no RECON or STANDARDS token, so neither section is written.
[ "$SHORT" -eq 0 ] || TEMPLATE="$SKILL_DIR/references/plan-review-prompt-short.md"
REPO_NAME="${REPO_NAME:-$(basename "$REPO_DIR")}"
STATE_DIR="${FORGE_CODEX_STATE_DIR:-$SKILL_DIR/.state}"
CONFIG_FILE="${FORGE_CODEX_EXEC_SKILL_DIR:-$SKILL_DIR}/forge.config.json"

python3 - "$RUN_DIR" "$REPO_DIR" "$REPO_NAME" "$RECON_FILE" "$CHECKS_FILE" "$MAX_KB" "$CONTEXT" \
    "$SHORT" "$UNIT" "$RULINGS" "$TEMPLATE" "$DELTA_TEMPLATE" "$STANDARDS" "$STATE_DIR" "$SCRIPT_DIR" \
    "$CONFIG_FILE" "$FULL" "$REDO" "$EXTRA_ROUND" "$SINCE" "$BIG_OK" <<'PY'
import datetime
import difflib
import glob
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import time

(run_dir, repo_dir, repo_name, recon_file, checks_file, max_kb, context, short, unit, rulings_arg,
 template_file, delta_template_file, standards_file, state_dir, script_dir, config_file, full, redo,
 extra_round, since_arg, big_plan_ok) = sys.argv[1:22]
short = short == "1"
full = full == "1"
redo = redo == "1"
extra_round = extra_round or None
big_plan_ok = big_plan_ok or None
# Absolute, so the printed paths and START/WATCH commands work from any directory.
run_dir = os.path.abspath(run_dir)
repo_dir = os.path.abspath(repo_dir)
recon_file = os.path.abspath(recon_file)
try:
    max_kb = int(max_kb)
    context = int(context)
except ValueError:
    print("error: --max-excerpt-kb and --context-lines take whole numbers", file=sys.stderr)
    sys.exit(64)

# forge's phase parser, so fenced examples are skipped and ids match run_context.
sys.path.insert(0, script_dir)
from run_context import _FENCE_LINE, _PHASE_HEADING, _PHASES_LINE, _TOP_HEADING_LINE, _plan_phases

LINE_CAP = 120
RULINGS_CAP = 40 * 1024
DEFAULT_CAP = 2
PLAN_SIZE_LIMIT = 80 * 1024
GROWTH_LIMIT = 1.25
EFFORT_ORDER = ["low", "medium", "high", "xhigh", "max"]
plan_file = os.path.join(run_dir, "plan.md")


def fail(message):
    print(f"error: {message}", file=sys.stderr)
    sys.exit(64)


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


# Config: roles.plan-review.provider (default claude), thresholds.planReviewRounds (default 2) and
# codex.roles.plan-review.effort (caps the effort of rounds 2 and later).
provider, cap, config_effort = "claude", DEFAULT_CAP, None
if os.path.isfile(config_file):
    try:
        with open(config_file, encoding="utf-8") as handle:
            config = json.load(handle)
    except (OSError, ValueError) as exc:
        fail(f"cannot read forge config {config_file}: {exc}")
    if isinstance(config, dict):
        roles = config.get("roles")
        role = roles.get("plan-review") if isinstance(roles, dict) else None
        if isinstance(role, dict) and isinstance(role.get("provider"), str) and role["provider"]:
            provider = role["provider"]
        thresholds = config.get("thresholds")
        value = thresholds.get("planReviewRounds") if isinstance(thresholds, dict) else None
        # bool is an int subclass; true must not mean a cap of 1.
        if isinstance(value, int) and not isinstance(value, bool) and value >= 1:
            cap = value
        codex_config = config.get("codex")
        codex_roles = codex_config.get("roles") if isinstance(codex_config, dict) else None
        codex_role = codex_roles.get("plan-review") if isinstance(codex_roles, dict) else None
        if isinstance(codex_role, dict) and isinstance(codex_role.get("effort"), str):
            config_effort = codex_role["effort"]
# Rounds 2 and later: high, or the configured effort when it is known and lower.
if config_effort in EFFORT_ORDER and EFFORT_ORDER.index(config_effort) <= EFFORT_ORDER.index("high"):
    later_effort = config_effort
else:
    later_effort = "high"

plan_text = read(plan_file)
# On-disk size of the whole plan, before CRLF normalization and before any unit cut.
plan_disk_bytes = os.path.getsize(plan_file)
recon_is_plan = os.path.realpath(recon_file) == os.path.realpath(plan_file)

# --rulings: a relative path resolves against the run dir only.
extra_rulings = []
for name in [item for item in rulings_arg.split("\n") if item]:
    path = name if os.path.isabs(name) else os.path.join(run_dir, name)
    if not os.path.isfile(path):
        fail(f"rulings file not found: {path}")
    extra_rulings.append(path)


FENCE_OPEN = re.compile(r" {0,3}(`{3,}(?=[^`]*$)|~{3,})")
# "Phase <id>" naming one phase: no other digit before the colon, the closing ** or the end, so a range or
# list such as "Phase 1-3" or "Phase 2 and 3" belongs to no single phase and is kept.
ONE_PHASE = r"Phase ([A-Za-z]*[0-9]+)(?![A-Za-z0-9])[^:*\d]*(?::|\*\*|\Z)"
LABEL_LINE = re.compile(r"\*\*" + ONE_PHASE)
LABEL_TEXT = re.compile(r"\*\*(.*?)\*\*")
ANY_HEADING = re.compile(r"#{1,6}\s")
TABLE_SEPARATOR = re.compile(r"\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*\Z")
# How many labelled blocks and table rows the last cut_unit call omitted outside ## Phases.
cut_stats = {"omitted": 0}


def fence_step(fence, line):
    # Returns the fence open after this line: (char, length) or None.
    if fence is None:
        match = FENCE_OPEN.match(line)
        return (match.group(1)[0], len(match.group(1))) if match else None
    char, length = fence
    stripped = line.strip()
    if len(line) - len(line.lstrip(" ")) <= 3 and len(stripped) >= length and stripped == char * len(stripped):
        return None
    return fence


def row_phase(line):
    # The one phase id a table row's first cell names ("Phase 2", "Phase 2: x", "Phase 2 x"), else None.
    cell = line.strip()[1:].split("|", 1)[0].strip()
    match = re.match(ONE_PHASE, cell)
    return match.group(1) if match else None


def cut_unit(text, unit_id, source=None):
    # Keeps the text outside ## Phases and this unit's phase body; other phase bodies become a note.
    # Outside ## Phases, another phase's block (its **Phase <id> ...** label line up to the next line that
    # starts with ** or a heading) and table rows whose first cell names another phase are omitted too,
    # each with a note.
    phases, error = _plan_phases(text)
    where = f"{source}: " if source else ""
    if error:
        fail(f"{where}{error}")
    ids = [phase["id"] for phase in phases]
    if unit_id not in ids:
        fail(f"{where}unknown --unit {unit_id}; phases found: {', '.join(ids) or 'none'}")
    others = set(ids) - {unit_id}
    lines = re.split(r"\r?\n", text)
    start = next(index for index, line in enumerate(lines) if _PHASES_LINE.match(line))
    kept = []
    state = {"after_note": False, "omitted": 0}

    def emit(line):
        # One blank line follows each note: a blank line right after it is absorbed, other text gets one.
        if state["after_note"]:
            state["after_note"] = False
            if line.strip():
                kept.append("")
        kept.append(line)

    def note(message):
        if state["after_note"]:
            state["after_note"] = False
            kept.append("")
        elif kept and kept[-1].strip():
            kept.append("")
        kept.append(message)
        state["after_note"] = True

    table = []

    def flush_table():
        # The first row is the header; a separator row is always kept.
        dropped = 0
        for index, row in enumerate(table):
            if index > 0 and not TABLE_SEPARATOR.match(row) and row_phase(row) in others:
                dropped += 1
                continue
            emit(row)
        if dropped:
            state["omitted"] += dropped
            note(f"({dropped} row{'' if dropped == 1 else 's'} for other phases omitted.)")
        table.clear()

    fence = None
    # Under ## Phases a fence line toggles, as in _plan_phases, so both find the same phase headings.
    fenced = False
    in_phases = False
    current = None  # phase id under ## Phases
    block = None  # phase id of the labelled block outside ## Phases
    for index, line in enumerate(lines):
        if index == start:
            if table:
                flush_table()
            block, in_phases, fence = None, True, None
            emit(line)
            continue
        if in_phases:
            fenced ^= bool(_FENCE_LINE.match(line))
            if not fenced and _TOP_HEADING_LINE.match(line):
                in_phases, current = False, None
            elif not fenced and _PHASE_HEADING.match(line):
                current = _PHASE_HEADING.match(line).group(1)
                emit(line)
                if current != unit_id:
                    note(f"(Phase {current} is reviewed in its own unit; body omitted.)")
                continue
            if in_phases:
                if current is None or current == unit_id:
                    emit(line)
                continue
        was_fenced = fence is not None
        fence = fence_step(fence, line)
        if was_fenced or fence is not None:
            if table:
                flush_table()
            if block is None:
                emit(line)
            continue
        label = LABEL_LINE.match(line)
        if line.startswith("**") or ANY_HEADING.match(line):
            if table:
                flush_table()
            block = None
            if label and label.group(1) in others:
                block = label.group(1)
                bold = LABEL_TEXT.match(line)
                label_text = (bold.group(1) if bold else line[2:]).strip()
                state["omitted"] += 1
                note(f"({label_text} - reviewed in its own unit; omitted.)")
                continue
            emit(line)
            continue
        if block is not None:
            continue
        if line.lstrip().startswith("|"):
            table.append(line)
            continue
        if table:
            flush_table()
        emit(line)
    if table:
        flush_table()
    if state["after_note"]:
        kept.append("")
    cut_stats["omitted"] = state["omitted"]
    return "\n".join(kept), phases


reviewed_plan = plan_text
unit_title, unit_ids, unit_omitted = "", [], 0
if unit:
    reviewed_plan, unit_phases = cut_unit(plan_text, unit)
    unit_omitted = cut_stats["omitted"]
    unit_ids = [phase["id"] for phase in unit_phases]
    unit_title = next(phase["title"] for phase in unit_phases if phase["id"] == unit)


# ---- Rounds -------------------------------------------------------------------------------------
# Nothing is written until the round is decided, so a refused build leaves the run dir unchanged.
pending = {}  # path -> text, written in this order once the round is decided


def sha256_text(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def key_suffix(key):
    return "" if key == "plan" else f"-{key}"


def state_path(key):
    return os.path.join(run_dir, f"plan-review-rounds{key_suffix(key)}.json")


def rulings_path(key, number):
    return os.path.join(run_dir, f"plan-review-rulings-r{number}{key_suffix(key)}.md")


def copy_name(key, number):
    return f"plan.reviewed-r{number}{key_suffix(key)}.md"


def load_state(key):
    path = state_path(key)
    if not os.path.exists(path):
        return []
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError) as exc:
        fail(f"cannot read round state {path}: {exc}")
    valid = isinstance(data, list) and all(
        isinstance(item, dict) and isinstance(item.get("round"), int) and isinstance(item.get("reviewed_sha256"), str)
        for item in data
    )
    if not valid:
        fail(f"round state {path} is not a list of round entries")
    return data


def folded(key, entry):
    path = rulings_path(key, entry["round"])
    return path in pending or os.path.isfile(path)


def copy_text(entry):
    # The entry's saved copy, or None when it is missing or no longer matches the recorded hash.
    if not entry.get("copy"):
        return None
    path = os.path.join(run_dir, entry["copy"])
    if path in pending:
        data = pending[path].encode("utf-8")
    else:
        try:
            with open(path, "rb") as handle:
                data = handle.read()
        except OSError:
            return None
    if hashlib.sha256(data).hexdigest() != entry["reviewed_sha256"]:
        return None
    return data.decode("utf-8", errors="replace")


def utc_now():
    return datetime.datetime.now(datetime.timezone.utc)


HEADING_LINE = re.compile(r"#{1,6}\s")


def section_blocks(lines):
    # Blocks run from one heading outside a fence to the next, plus one for text before the first.
    headings, fenced = [], False
    for index, line in enumerate(lines):
        if _FENCE_LINE.match(line):
            fenced = not fenced
        elif not fenced and HEADING_LINE.match(line):
            headings.append(index)
    starts = headings if headings and headings[0] == 0 else [0] + headings
    return list(zip(starts, starts[1:] + [len(lines)])), headings


def build_delta(base_text, current_text, from_name, to_name):
    old, new = base_text.split("\n"), current_text.split("\n")
    diff = "\n".join(difflib.unified_diff(old, new, from_name, to_name, n=3, lineterm=""))
    blocks, headings = section_blocks(new)
    owner = []
    for index, (start, end) in enumerate(blocks):
        owner += [index] * (end - start)
    changed = set()
    for tag, _, _, j1, j2 in difflib.SequenceMatcher(None, old, new).get_opcodes():
        if tag in ("replace", "insert"):
            changed.update(owner[j] for j in range(j1, j2))
        elif tag == "delete":
            # A deletion belongs to the block holding the line just before it, or the first block.
            changed.add(owner[j1 - 1] if j1 > 0 else 0)
    real_lines = len(new) - (1 if new and new[-1] == "" else 0)
    sections, changed_text = [], []
    for index in sorted(changed):
        start, end = blocks[index]
        body = "\n".join(new[start:end])
        last_line = max(start + 1, min(end, real_lines))
        sections.append(f"[lines {start + 1}-{last_line} of {to_name}]\n{body.rstrip()}")
        changed_text.append(body)
    outline = "\n".join(f"{index + 1}: {new[index]}" for index in headings)
    return {
        "diff": diff or "(no changes)",
        "sections": "\n\n".join(sections) or "(no changed sections)",
        "outline": outline or "(no headings)",
        "changed_text": "\n".join(changed_text),
    }


number = None
mode = "full"
reason = None
baseline = None
delta = None
extra_recorded = None
big_recorded = None
key = unit or "plan"
state_entries = None  # the key's new state list, or None when it is unchanged
round_kind = None
prompt_rulings = list(extra_rulings)
since_path = None

if not short:
    if not unit and glob.glob(os.path.join(glob.escape(run_dir), "plan-review-rounds-*.json")):
        fail("this run dir reviews by unit; switching back to whole-plan review is not supported")
    entries = load_state(key)
    plan_entries = load_state("plan") if unit else entries
    current_sha = sha256_text(reviewed_plan)
    last = entries[-1] if entries else None

    if since_arg:
        since_path = since_arg if os.path.isabs(since_arg) else os.path.join(run_dir, since_arg)
        if entries or (unit and plan_entries):
            fail("--since adopts a plan only before its first tracked round; this run dir already has rounds")
        if not extra_rulings:
            fail("--since needs the earlier rulings with at least one --rulings <file>")
        if not os.path.isfile(since_path):
            fail(f"--since file not found: {since_path}")
    if redo and (last is None or folded(key, last) or last["reviewed_sha256"] == current_sha):
        fail(f"--redo rebuilds only a last round of {key} that is not folded, after the plan changed")

    prior = entries
    if last is not None and last["reviewed_sha256"] == current_sha:
        round_kind = "rebuild"
        number, prior, extra_recorded = last["round"], entries[:-1], last.get("extra_round")
        big_recorded = last.get("big_plan_ok")
    elif last is not None and not folded(key, last):
        if not redo:
            fail(
                f"round {last['round']} of {key} has no rulings file. If it was reviewed, fold it and write "
                f"{rulings_path(key, last['round'])}, then build again. If it was never sent, pass --redo."
            )
        round_kind = "redo"
        number, prior, extra_recorded = last["round"], entries[:-1], last.get("extra_round")
        # A redo keeps the replaced entry's OK; words passed now replace it.
        big_recorded = big_plan_ok or last.get("big_plan_ok")
    else:
        round_kind = "new"
        if last is not None:
            number = last["round"] + 1
            # A folded round with no review text may have ruled on an empty review; warn, do not stop.
            reviews = [
                os.path.join(run_dir, f"plan-review{tag}-r{last['round']}{key_suffix(key)}.md")
                for tag in ("", "-claude")
            ]

            def has_text(path):
                try:
                    with open(path, encoding="utf-8") as handle:
                        return bool(handle.read().strip())
                except OSError:
                    return False

            if not any(has_text(path) for path in reviews):
                print(
                    f"warn: round {last['round']} of {key} has a rulings file but no review at {reviews[0]} "
                    f"or {reviews[1]}; check that its rulings did not rule on an empty review.",
                    file=sys.stderr,
                )
        else:
            folded_plan = [entry["round"] for entry in plan_entries if folded("plan", entry)] if unit else []
            number = max(folded_plan) + 1 if folded_plan else 1
        adopted_round = max(1, cap - 1)
        if since_path:
            number = adopted_round + 1
        if number > cap and not extra_round:
            print(
                f"PLAN_REVIEW_CAP_REACHED rounds={number - 1} cap={cap} key={key}: stop reviewing this plan; "
                f"fold what you have, decide with the user, or pass --extra-round \"<the user's words>\"",
                file=sys.stderr,
            )
            sys.exit(67)
        if extra_round and number <= cap:
            print(f"warn: --extra-round is not needed for round {number} of {cap}", file=sys.stderr)
        elif extra_round:
            extra_recorded = extra_round
        if since_path:
            since_text = read(since_path)
            if unit:
                since_text, _ = cut_unit(since_text, unit, since_path)
            adopted = {
                "key": key, "round": adopted_round, "mode": "adopted", "reviewed_sha256": sha256_text(since_text),
                "copy": copy_name(key, adopted_round), "prompt": None, "reason": "adopted with --since",
                "extra_round": None, "big_plan_ok": None, "plan_bytes": len(since_text.encode("utf-8")),
                "since": since_path, "at": utc_now().isoformat(timespec="seconds"),
            }
            pending[os.path.join(run_dir, adopted["copy"])] = since_text
            pending[rulings_path(key, adopted_round)] = "\n\n".join(
                f"#### {os.path.basename(path)}\n{read(path).strip()}" for path in extra_rulings
            ) + "\n"
            prior = entries + [adopted]
            # The adopted round's rulings file now holds them.
            prompt_rulings = []
        big_recorded = big_plan_ok

    # Size and unit checks (new rounds and redos; a rebuild of identical content skips them). Nothing
    # has been written yet, so a refusal leaves the run dir unchanged.
    def refuse(token, message):
        print(token)
        print(message, file=sys.stderr)
        sys.exit(68)

    checked = round_kind in ("new", "redo")
    if checked and not big_recorded and plan_disk_bytes > PLAN_SIZE_LIMIT:
        refuse(
            f"PLAN_TOO_LARGE bytes={plan_disk_bytes} limit={PLAN_SIZE_LIMIT}",
            f"plan.md is {plan_disk_bytes // 1024} KB, over the {PLAN_SIZE_LIMIT // 1024} KB review limit. Split the "
            f"work into separate plans, one PR each, or ask the user; pass --big-plan-ok \"<the user's words>\" "
            f"only after they agree.",
        )
    if round_kind == "new" and unit and not big_recorded:
        refuse(
            f"UNIT_NEEDS_OK unit={unit}",
            "Reviewing a plan in parts needs the user's OK: each part is a separate Codex session and a part "
            "cannot see conflicts with other phases. Prefer separate plans; pass --big-plan-ok "
            "\"<the user's words>\" only after they agree.",
        )

    # Mode: full on a key's first round or --full; delta against the latest folded round otherwise.
    baseline = next((entry for entry in reversed(prior) if folded(key, entry)), None)
    cur_bytes = len(reviewed_plan.encode("utf-8"))
    # Growth check against the last folded round: its saved copy, else its recorded plan_bytes.
    if checked and baseline is not None:
        base_copy = copy_text(baseline)
        base_bytes = len(base_copy.encode("utf-8")) if base_copy is not None else baseline.get("plan_bytes")
        if not isinstance(base_bytes, int) or isinstance(base_bytes, bool) or base_bytes <= 0:
            print(f"PLAN_GROWTH_UNCHECKED: no size recorded for round {baseline['round']} of {key}",
                  file=sys.stderr)
        elif cur_bytes > GROWTH_LIMIT * base_bytes and not big_recorded:
            pct = (cur_bytes - base_bytes) * 100 // base_bytes
            refuse(
                f"PLAN_GREW from={base_bytes} to={cur_bytes} pct={pct}",
                f"The plan grew {pct}% since round {baseline['round']} was reviewed (limit 25%). Fold only "
                f"findings that change the code. Ask the user; pass --big-plan-ok \"<the user's words>\" only "
                f"after they agree.",
            )
    if round_kind == "rebuild" and last.get("mode") == "full":
        mode, reason = "full", last.get("reason")
    elif baseline is None:
        mode = "full"
    elif full:
        mode, reason = "full", "--full"
    else:
        base_text = copy_text(baseline)
        if base_text is None:
            reason = "baseline copy missing or changed"
        else:
            delta = build_delta(base_text, reviewed_plan, baseline["copy"], copy_name(key, number))
            delta_size = len(delta["diff"].encode("utf-8")) + len(delta["sections"].encode("utf-8"))
            if delta_size > len(reviewed_plan.encode("utf-8")):
                reason, delta = "large change", None
            else:
                mode = "delta"

    prompt_name = f"plan-review-prompt{key_suffix(key)}.md"
    # Every build writes this round's copy, so a rebuild restores one that was lost or changed.
    pending[os.path.join(run_dir, copy_name(key, number))] = reviewed_plan
    if round_kind == "rebuild":
        if last.get("mode") != mode:
            last["mode"], last["reason"] = mode, reason
            state_entries = entries
    else:
        entry = {
            "key": key, "round": number, "mode": mode, "reviewed_sha256": current_sha,
            "copy": copy_name(key, number), "prompt": prompt_name, "reason": reason,
            "extra_round": extra_recorded, "big_plan_ok": big_recorded, "plan_bytes": cur_bytes, "since": None,
            "at": utc_now().isoformat(timespec="seconds"),
        }
        state_entries = prior + [entry]

    # PRIOR RULINGS: rounds before this one, newest first; then the plan key's for a unit; then --rulings.
    ruling_files = [
        rulings_path(key, entry["round"])
        for entry in sorted(prior, key=lambda item: item["round"], reverse=True)
        if entry["round"] < number and folded(key, entry)
    ]
    if unit:
        ruling_files += [
            rulings_path("plan", entry["round"])
            for entry in sorted(plan_entries, key=lambda item: item["round"], reverse=True)
            if folded("plan", entry)
        ]
    prompt_rulings = ruling_files + prompt_rulings


def rulings_block(paths):
    # The newest file is always kept (cut at 40 KB if it alone is larger); older ones drop oldest first.
    parts = [(os.path.basename(path), f"#### {os.path.basename(path)}\n{(pending.get(path) or read(path)).strip()}")
             for path in paths]
    if not parts:
        return "(none: first review round)"
    dropped = []
    while len(parts) > 1 and len("\n\n".join(part for _, part in parts).encode("utf-8")) > RULINGS_CAP:
        dropped.append(parts.pop()[0])
    text = "\n\n".join(part for _, part in parts)
    encoded = text.encode("utf-8")
    cut = len(encoded) > RULINGS_CAP
    if cut:
        text = encoded[:RULINGS_CAP].decode("utf-8", errors="ignore").rstrip()
    if cut or dropped:
        left_out = f"; left out: {', '.join(reversed(dropped))}" if dropped else ""
        text += f"\n(rulings cut at 40 KB{left_out})"
    return text


rulings = rulings_block(prompt_rulings)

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


def dedupe(refs, seen):
    out = []
    for ref in refs:
        if ref not in seen:
            seen.add(ref)
            out.append(ref)
    return out


resolved_cache = {}
repo_files = None
ambiguous = {}
resolved_by_name = {}


def inside(name):
    full_path = os.path.realpath(os.path.join(repo_dir, name))
    return full_path.startswith(os.path.realpath(repo_dir) + os.sep) and os.path.isfile(full_path)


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


# A delta round takes refs from the changed blocks only, and recon refs only for files they cite.
unchanged_skipped = []
if delta is not None:
    plan_refs, unattached, cited_named = find_refs(delta["changed_text"])
    recon_refs = []
    if not recon_is_plan:
        cited = {resolve_path(path) for path, _ in plan_refs} | {resolve_path(name) for name in cited_named}
        cited.discard(None)
        for raw, rng in find_refs(read(recon_file))[0]:
            if resolve_path(raw) in cited:
                recon_refs.append((raw, rng))
            else:
                unchanged_skipped.append(f"{raw}:{rng}")
else:
    plan_refs, unattached, _ = find_refs(reviewed_plan)
    recon_refs = []
    if not short and not (unit and recon_is_plan):
        recon_refs, recon_unattached, _ = find_refs(read(recon_file))
        if not unit and not recon_is_plan:
            unattached += recon_unattached

seen = set()
plan_refs = dedupe(plan_refs, seen)
recon_refs = dedupe(recon_refs, seen)
unchanged_skipped = list(dict.fromkeys(unchanged_skipped))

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


unit_recon_split = unit and delta is None
plan_pieces = pieces_for(ranges_for(plan_refs + ([] if unit_recon_split else recon_refs)))
unit_skipped = []
if unit_recon_split and recon_refs:
    covered = {(path, start, end) for _, path, start, end in plan_pieces}
    for _, path, start, end in pieces_for(ranges_for(recon_refs)):
        if not any(p == path and s <= start and end <= e for p, s, e in covered):
            unit_skipped.append(f"{path}:{start}-{end}")


def render(path, start, end):
    body = "\n".join(f"{line_no:>5}  {line}" for line_no, line in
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
if unchanged_skipped:
    tail.append(f"Not inlined (unchanged sections): {', '.join(unchanged_skipped)}")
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
    where = "the changed sections" if delta is not None else "the investigation"
    excerpts = f"(no file:line references found in {where})\n"
else:
    excerpts = "\n".join(chunks) + ("\n" if chunks and tail else "") + "".join(line + "\n" for line in tail)

suffix = f"-{unit}" if unit else ""
excerpts_file = os.path.join(run_dir, f"excerpts{suffix}.md")
out_file = os.path.join(run_dir, f"plan-review-prompt{suffix}.md")
round_tag = "" if short else f"-r{number}{suffix}"
codex_out = os.path.join(run_dir, f"plan-review{round_tag}.md")
claude_out = os.path.join(run_dir, f"plan-review-claude{round_tag}.md")
codex_thread = os.path.join(run_dir, f"codex-plan{round_tag}.thread")
codex_log = os.path.join(run_dir, f"codex-plan{round_tag}.jsonl")

if checks_file and os.path.isfile(checks_file) and os.path.getsize(checks_file) > 0:
    checks = read(checks_file).strip()
elif short:
    checks = "(none)"
elif delta is not None:
    checks = "(no additional checks; verify the changed sections against the investigation)"
else:
    checks = "(no additional checks; verify the plan's phases and public API contract against the investigation)"
if unit and delta is not None:
    checks = (f"Review unit: Phase {unit} ({unit_title}). Review the changes to this phase and what they break "
              f"in the rest of the plan.\n{checks}")
elif unit:
    omitted_text = ("Other phase bodies, and blocks and table rows labelled for other phases, are omitted"
                    if unit_omitted else "Other phase bodies are omitted")
    checks = (
        f"Review unit: Phase {unit} ({unit_title}), one of {len(unit_ids)} phases ({', '.join(unit_ids)}). "
        f"Review this phase in full, against the plan sections outside ## Phases. {omitted_text}; report a contradiction between this phase and the rest of the plan as a finding.\n"
        f"{checks}"
    )

if unit and recon_is_plan:
    recon = "(no separate recon; the plan above is the investigation)"
else:
    recon = read(recon_file).strip()

values = {
    "REPO": repo_name,
    "REPO_DIR": repo_dir,
    "CHECKS": checks,
    "OUT_PATH": codex_out,
    "PLAN": reviewed_plan.strip(),
    "RECON": recon,
    "EXCERPTS": excerpts.strip(),
    "STANDARDS": read(standards_file).strip(),
    "PRIOR_RULINGS": rulings,
}
if delta is not None:
    template_file = delta_template_file
    values.update({
        "DIFF": delta["diff"],
        "CHANGED_SECTIONS": delta["sections"],
        "OUTLINE": delta["outline"],
        "COPY_PATH": os.path.join(run_dir, copy_name(key, number)),
        "RECON_PATH": "(the plan is the investigation)" if recon_is_plan else recon_file,
        "ROUND": str(number),
        "CAP": str(cap),
        "PREV_ROUND": str(baseline["round"]),
        "ROUND_TEXT": (f"an extra round the user approved past the cap of {cap}" if number > cap
                       else f"round {number} of at most {cap}"),
    })


def atomic_write(path, text):
    handle, temp = tempfile.mkstemp(dir=run_dir, prefix=".plan-review-", suffix=".tmp")
    try:
        with os.fdopen(handle, "w", encoding="utf-8", newline="") as out:
            out.write(text)
        os.replace(temp, path)
    except BaseException:
        try:
            os.unlink(temp)
        except OSError:
            pass
        raise


# Writes: a redo moves the round's earlier review outputs aside, then saved copies (and an adopted
# round's rulings), then excerpts and prompt, then the state file last.
if round_kind == "redo":
    stamp = utc_now().strftime("%Y%m%dT%H%M%SZ")
    for path in (codex_out, claude_out, codex_thread, codex_log):
        if os.path.exists(path):
            os.replace(path, f"{path}.superseded-{stamp}")
for path, text in pending.items():
    atomic_write(path, text)

stale_prompt = os.path.join(run_dir, "plan-review-prompt.md")
if unit and os.path.isfile(stale_prompt):
    print(f"warn: {stale_prompt} is not this unit's prompt; send the PLAN_REVIEW_PROMPT path below "
          f"(plan-review-prompt-{unit}.md)", file=sys.stderr)
with open(excerpts_file, "w", encoding="utf-8") as handle:
    handle.write(excerpts)
# One pass over the template only: a token inside an inserted value stays literal.
text = re.sub(r"\{\{([A-Z_]+)\}\}", lambda match: values.get(match.group(1), match.group(0)),
              read(template_file).strip())
with open(out_file, "w", encoding="utf-8") as handle:
    handle.write(text + "\n")
if state_entries is not None:
    atomic_write(state_path(key), json.dumps(state_entries, indent=2) + "\n")

limit_active = False
marker = os.path.join(state_dir, "usage-limit.json")
if os.path.isfile(marker):
    try:
        with open(marker, encoding="utf-8") as handle:
            data = json.load(handle)
        codex_home = os.environ.get("CODEX_HOME") or f"{os.environ.get('HOME', '')}/.codex"
        if data.get("codex_home") == codex_home and int(data.get("reset_epoch", 0)) > time.time():
            limit_active = True
            print(f"CODEX_LIMIT_ACTIVE until={data.get('reset_at', '')} marker={marker}")
    except (OSError, ValueError, TypeError, AttributeError):
        pass

# Reviewers: provider claude reviews alone; provider codex adds Claude on round 1, and Claude
# replaces Codex while the usage marker is active. A short plan gets one reviewer.
if provider != "codex" or limit_active:
    reviewers = "claude"
elif not short and number == 1:
    reviewers = "codex+claude"
else:
    reviewers = "codex"

if not short:
    print(f"PLAN_REVIEW_ROUND {number}/{cap} key={key} mode={mode} rulings_out={rulings_path(key, number)}"
          + (f" reason={reason}" if reason else ""))
# Rounds 2 and later: Codex runs at later_effort and the Claude reviewer at high. claude_effort is printed
# whatever the reviewers, because a Codex round can fall back to the Claude reviewer.
round_effort = later_effort if not short and number >= 2 else None
print(f"PLAN_REVIEWERS {reviewers} codex_out={codex_out} claude_out={claude_out}"
      + (" claude_effort=high" if round_effort else ""))
if "codex" in reviewers:
    quote = shlex.quote
    print(f"START bash ~/.claude/skills/forge/scripts/codex-exec.sh start --role plan-review "
          f"--thread-file {quote(codex_thread)} --prompt-file {quote(out_file)} --cd {quote(repo_dir)} "
          f"--sandbox read-only --log {quote(codex_log)} --out {quote(codex_out)}"
          + (f" --effort {round_effort}" if round_effort else ""))
    print(f"WATCH bash ~/.claude/skills/forge/scripts/codex-exec.sh watch --log {quote(codex_log)} "
          f"--out {quote(codex_out)}")
print(
    f"PLAN_REVIEW_PROMPT {out_file} bytes={os.path.getsize(out_file)} "
    f"excerpts_bytes={os.path.getsize(excerpts_file)} refs={len(chunks)} omitted={len(skipped)}"
)
PY
