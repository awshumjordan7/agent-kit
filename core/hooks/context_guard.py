#!/usr/bin/env python3
"""UserPromptSubmit/PostToolUse hook: non-blocking handoff notices at 300k and 400k.

The main session gets a handoff notice when usage first passes 300k tokens, and a
second notice when it first passes 400k. A session that jumps past 400k in one step
gets only the 400k notice. Nothing is blocked.

As a PreToolUse hook, registered in the implementer agent frontmatter, it
guards only that sub-agent: one soft
block at 250k, then at 300k every tool call except progress-file edits and
StructuredOutput is blocked. Other sub-agents and the main session pass through.

As a PostToolUse hook on a sub-agent, it counts the agent's model responses and adds
a TURN LIMIT NOTICE 12 and 4 turns before the agent file's maxTurns, but only when
that agent file announces the notice. The notice states facts; the agent file says what to do.

Fail-open by design: exit 0 silently on any missing/unreadable transcript,
other subagent payload, or parse error, same contract as the other hooks here.
"""

import glob
import json
import os
import re
import shlex
import sys
import time

try:
    import fcntl
except ImportError:  # Windows: the turn notice runs without a lock.
    fcntl = None

BAND_300K = 300_000
BAND_400K = 400_000
BANDS = (BAND_300K, BAND_400K)
RESET_BELOW = 120_000
IMPL_SOFT_AT = 250_000
IMPL_HARD_AT = 300_000

STATE_DIR = os.environ.get("CONTEXT_GUARD_STATE_DIR") or os.path.expanduser(
    "~/.claude/hooks/state/context-guard"
)

SESSION_ID_RE = re.compile(r"[0-9A-Za-z-]{1,128}")
# Flag files written by workflow-maxxing when a session's auto-handoff switch is off.
_STATE_DIR_OVERRIDE = os.environ.get("CONTEXT_GUARD_STATE_DIR") or ""
AUTO_HANDOFF_DIR = os.path.join(
    _STATE_DIR_OVERRIDE
    if os.path.isabs(_STATE_DIR_OVERRIDE)
    else os.path.expanduser("~/.claude/hooks/state/context-guard"),
    "auto-handoff",
)

NOTICE = (
    "Context guard: ~{n}k tokens. This session is {band_text} and a handoff is one command away: "
    "rewrite STATE.md, then run "
    "`{python} ~/.claude/scripts/handoff.py <STATE.md> <new-session-name> --transcript {transcript}` "
    "as one bare Bash call (a redirect, pipe, `;` or `cd` prefix keeps it inside the Bash sandbox, where it fails), "
    "then message the successor. Nothing is blocked; hand off when the run reaches a good stopping point."
)
# On Windows `python3` is usually the Microsoft Store stub; name the interpreter running this hook.
NOTICE_PYTHON = '"' + sys.executable.replace("\\", "/") + '"' if sys.platform == "win32" else "python3"

IMPLEMENTER_AGENT = "implementer"
PROGRESS_MARKER = "/impl-progress-"
PROGRESS_TOOLS = ("Write", "Edit", "Read")
AGENT_ID_SHAPE = re.compile(r"^[\w-]+$")
IMPL_SOFT_MESSAGE = (
    "Context is at {n}k. If little work remains, retry this call and finish. "
    "Otherwise update your progress file and return status PARTIAL."
)
IMPL_HARD_MESSAGE = "Context limit reached. Update your progress file and return status PARTIAL now."

TURN_RULE_TEXT = "TURN LIMIT NOTICE"
TURN_FIRST_MARGIN = 12
TURN_FINAL_MARGIN = 4
MAX_TURNS_RE = re.compile(r"^maxTurns:\s*(\d+)", re.MULTILINE)
COORDINATOR_PREFIX = "The coordinator sent a message while you were working:"
TURN_NOTICE = "TURN LIMIT NOTICE from agent-kit's turn guard: {used} of {max} turns used, {left} left."
TURN_FINAL_NOTICE = "FINAL TURN LIMIT NOTICE from agent-kit's turn guard: {used} of {max} turns used, {left} left."


def find_last_assistant_usage(path, block_size=65536):
    """Read the file backward in chunks and return the last event with
    type == 'assistant' and a non-empty message.usage, without loading the
    whole file into memory.
    """
    with open(path, "rb") as f:
        f.seek(0, os.SEEK_END)
        pos = f.tell()
        buffer = b""
        while pos > 0:
            read_size = min(block_size, pos)
            pos -= read_size
            f.seek(pos)
            chunk = f.read(read_size)
            buffer = chunk + buffer
            lines = buffer.split(b"\n")
            buffer = lines[0]
            for raw in reversed(lines[1:]):
                raw = raw.strip()
                if not raw:
                    continue
                ev = try_parse(raw)
                if ev is None:
                    continue
                if ev.get("type") == "assistant" and ev.get("message", {}).get("usage"):
                    return ev
        raw = buffer.strip()
        if raw:
            ev = try_parse(raw)
            if (
                ev is not None
                and ev.get("type") == "assistant"
                and ev.get("message", {}).get("usage")
            ):
                return ev
    return None


def try_parse(raw):
    try:
        return json.loads(raw)
    except (ValueError, OSError):
        return None


def measure_from_transcript(transcript_path):
    ev = find_last_assistant_usage(transcript_path)
    if ev is None:
        return None
    usage = ev.get("message", {}).get("usage", {})
    return (
        (usage.get("input_tokens", 0) or 0)
        + (usage.get("cache_creation_input_tokens", 0) or 0)
        + (usage.get("cache_read_input_tokens", 0) or 0)
    )


def load_state(state_path):
    try:
        with open(state_path) as f:
            data = json.load(f)
    except (OSError, json.JSONDecodeError, ValueError):
        return {"band": 0, "blocked": False}
    return {"band": data.get("band", 0), "blocked": bool(data.get("blocked", False))}


def save_state(state_path, band, blocked):
    os.makedirs(os.path.dirname(state_path), exist_ok=True)
    tmp_path = state_path + ".tmp"
    with open(tmp_path, "w") as f:
        json.dump({"band": band, "blocked": blocked}, f)
    os.replace(tmp_path, state_path)


def prune_stale_state(max_age_days=14):
    cutoff = time.time() - max_age_days * 86400
    try:
        entries = list(os.scandir(STATE_DIR))
    except OSError:
        return
    for entry in entries:
        try:
            if not entry.is_file(follow_symlinks=False):
                continue
            if entry.stat(follow_symlinks=False).st_mtime < cutoff:
                os.remove(entry.path)
        except OSError:
            continue


def auto_handoff_off(session_id: str) -> bool:
    """True only when the session's flag file is a JSON object with autoHandoff == false."""
    path = os.path.join(AUTO_HANDOFF_DIR, f"{session_id}.json")
    try:
        with open(path, encoding="utf-8") as f:
            flag = json.load(f)
    except (OSError, ValueError, RecursionError, TypeError):
        return False
    return isinstance(flag, dict) and flag.get("autoHandoff") is False


def emit_hook_context(event_name, message):
    print(
        json.dumps(
            {
                "hookSpecificOutput": {
                    "hookEventName": event_name,
                    "additionalContext": message,
                }
            }
        )
    )


def find_agent_transcript(transcript_path, session_id, agent_id):
    """Sub-agent transcripts live under <session dir>/subagents/, optionally
    nested under workflows/<runId>/."""
    name = f"agent-{agent_id}.jsonl"
    if os.path.basename(transcript_path) == name:
        return transcript_path
    root = os.path.join(os.path.dirname(transcript_path), session_id, "subagents")
    matches = glob.glob(os.path.join(glob.escape(root), "**", name), recursive=True)
    return matches[0] if matches else None


def progress_file_call(payload):
    tool_name = payload.get("tool_name")
    if tool_name == "StructuredOutput":
        return True
    if tool_name not in PROGRESS_TOOLS:
        return False
    tool_input = payload.get("tool_input")
    path = tool_input.get("file_path") if isinstance(tool_input, dict) else None
    return isinstance(path, str) and PROGRESS_MARKER in path.replace("\\", "/")


def deny_tool_call(message):
    print(f"Blocked by context_guard hook (implementer context limit): {message}", file=sys.stderr)
    return 2


def implementer_pretool(payload):
    if payload.get("agent_type") != IMPLEMENTER_AGENT:
        return 0
    agent_id = payload.get("agent_id")
    session_id = payload.get("session_id")
    transcript_path = payload.get("transcript_path")
    if not all(isinstance(v, str) and v for v in (agent_id, session_id, transcript_path)):
        return 0
    if not AGENT_ID_SHAPE.match(agent_id):
        return 0
    agent_transcript = find_agent_transcript(transcript_path, session_id, agent_id)
    if not agent_transcript or not os.path.isfile(agent_transcript):
        return 0
    measure = measure_from_transcript(agent_transcript)
    if measure is None or measure < IMPL_SOFT_AT:
        return 0
    if measure >= IMPL_HARD_AT:
        return 0 if progress_file_call(payload) else deny_tool_call(IMPL_HARD_MESSAGE)
    state_path = os.path.join(STATE_DIR, f"impl-{agent_id}.json")
    if load_state(state_path)["blocked"]:
        return 0
    # An unsaved warning would block every call, so a failed save allows this one.
    save_state(state_path, IMPL_SOFT_AT, True)
    return deny_tool_call(IMPL_SOFT_MESSAGE.format(n=measure // 1000))


def agent_type_for(agent_transcript, payload):
    """agentType from the meta file beside the transcript, else the hook input's agent_type."""
    meta_path = agent_transcript[: -len(".jsonl")] + ".meta.json"
    try:
        with open(meta_path, encoding="utf-8") as f:
            meta = json.load(f)
    except (OSError, ValueError):
        meta = None
    if isinstance(meta, dict) and isinstance(meta.get("agentType"), str) and meta["agentType"]:
        return meta["agentType"]
    agent_type = payload.get("agent_type")
    return agent_type if isinstance(agent_type, str) else None


def agent_max_turns(cwd, agent_type):
    """maxTurns from the project or user agent file, or 0 when that file has no
    maxTurns or does not announce the turn notice."""
    if not agent_type or not AGENT_ID_SHAPE.match(agent_type):
        return 0
    candidates = []
    if isinstance(cwd, str) and cwd:
        candidates.append(os.path.join(cwd, ".claude", "agents", f"{agent_type}.md"))
    candidates.append(os.path.join(os.path.expanduser("~/.claude/agents"), f"{agent_type}.md"))
    for path in candidates:
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8") as f:
            text = f.read()
        match = MAX_TURNS_RE.search(text)
        if match and TURN_RULE_TEXT in text:
            return int(match.group(1))
        return 0
    return 0


def is_coordinator_message(event):
    content = event.get("message", {}).get("content")
    if isinstance(content, str):
        return content.startswith(COORDINATOR_PREFIX)
    return False


def count_new_turns(state):
    """Read the transcript from the saved offset, counting one turn per new
    message.id; a coordinator message resets the count. The offset moves only
    past the last complete line."""
    with open(state["transcript"], "rb") as f:
        f.seek(state["offset"])
        data = f.read()
    end = data.rfind(b"\n")
    if end < 0:
        return
    state["offset"] += end + 1
    for raw in data[: end + 1].split(b"\n"):
        raw = raw.strip()
        if not raw:
            continue
        ev = try_parse(raw)
        if not isinstance(ev, dict) or not isinstance(ev.get("message"), dict):
            continue
        if ev.get("type") == "assistant":
            message_id = ev["message"].get("id")
            if message_id and message_id != state["lastId"]:
                state["lastId"] = message_id
                state["turns"] += 1
        elif ev.get("type") == "user" and is_coordinator_message(ev):
            state["turns"] = 0
            state["notices"] = 0


def turn_notice(payload, session_id):
    """Return the notice text due for this sub-agent call, or None."""
    agent_id = payload.get("agent_id")
    transcript_path = payload.get("transcript_path")
    if not isinstance(agent_id, str) or not AGENT_ID_SHAPE.match(agent_id):
        return None
    if not isinstance(transcript_path, str) or not transcript_path:
        return None
    os.makedirs(STATE_DIR, exist_ok=True)
    state_path = os.path.join(STATE_DIR, f"turns-{agent_id}.json")
    fd = os.open(state_path, os.O_RDWR | os.O_CREAT, 0o600)
    with os.fdopen(fd, "r+", encoding="utf-8") as f:
        if fcntl is not None:
            fcntl.flock(f.fileno(), fcntl.LOCK_EX)
        raw = f.read()
        state = try_parse(raw) if raw.strip() else None
        if not isinstance(state, dict):
            agent_transcript = find_agent_transcript(transcript_path, session_id, agent_id)
            if not agent_transcript or not os.path.isfile(agent_transcript):
                return None
            max_turns = agent_max_turns(payload.get("cwd"), agent_type_for(agent_transcript, payload))
            state = {
                "transcript": agent_transcript,
                "maxTurns": max_turns,
                "offset": 0,
                "lastId": None,
                "turns": 0,
                "notices": 0,
            }
        message = None
        max_turns = state["maxTurns"]
        if max_turns > 0:
            count_new_turns(state)
            used = state["turns"]
            left = max(0, max_turns - used)
            if used >= max_turns - TURN_FINAL_MARGIN and state["notices"] < 2:
                state["notices"] = 2
                message = TURN_FINAL_NOTICE.format(used=used, max=max_turns, left=left)
            elif used >= max_turns - TURN_FIRST_MARGIN and state["notices"] < 1:
                state["notices"] = 1
                message = TURN_NOTICE.format(used=used, max=max_turns, left=left)
        f.seek(0)
        f.truncate()
        json.dump(state, f)
    return message


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError, OSError):
        return 0
    if not isinstance(payload, dict):
        return 0

    session_id = payload.get("session_id")
    if not isinstance(session_id, str) or not SESSION_ID_RE.fullmatch(session_id):
        return 0

    if payload.get("hook_event_name") == "PreToolUse":
        if not payload.get("agent_id"):
            return 0
        try:
            return implementer_pretool(payload)
        except (ValueError, OSError):
            return 0

    if payload.get("agent_id"):
        if payload.get("hook_event_name") != "PostToolUse":
            return 0
        try:
            message = turn_notice(payload, session_id)
        except (OSError, ValueError, TypeError, KeyError, AttributeError):
            return 0
        if message:
            emit_hook_context("PostToolUse", message)
        return 0

    transcript_path = payload.get("transcript_path")
    if not transcript_path or not os.path.isfile(transcript_path):
        return 0

    event_name = payload.get("hook_event_name")

    try:
        measure = measure_from_transcript(transcript_path)
    except (ValueError, OSError):
        return 0
    if measure is None:
        return 0

    state_path = os.path.join(STATE_DIR, f"{session_id}.json")
    state = load_state(state_path)

    if measure < RESET_BELOW and (state["band"] or state["blocked"]):
        state = {"band": 0, "blocked": False}
        try:
            save_state(state_path, state["band"], state["blocked"])
        except OSError:
            return 0

    reached = max((band for band in BANDS if measure >= band), default=0)
    if reached > state["band"]:
        if auto_handoff_off(session_id):
            return 0
        if not os.path.exists(state_path):
            prune_stale_state()
        try:
            save_state(state_path, reached, state["blocked"])
        except OSError:
            return 0
        if reached == BAND_300K:
            band_text = "past 300k"
        elif state["band"] == BAND_300K:
            band_text = "past 400k; this is the second notice"
        else:
            band_text = "past 400k"
        emit_hook_context(
            event_name,
            NOTICE.format(
                n=measure // 1000,
                band_text=band_text,
                transcript=shlex.quote(transcript_path),
                python=NOTICE_PYTHON,
            ),
        )

    return 0


if __name__ == "__main__":
    sys.exit(main())
