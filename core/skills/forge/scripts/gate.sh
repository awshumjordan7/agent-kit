#!/usr/bin/env bash

set -u

die() {
  printf '%s\n' "$1" >&2
  exit 2
}

shell_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

repo=''
run_dir=''
label=''
files_given=false
skip_tests=false
only_stages=''
only_given=false
commit_message=''
base=''
sha=''
no_stages=false
allow_empty=false
files_from_base=false
print_mode=false
reused=false
files=()

while (($#)); do
  case "$1" in
    --repo|--run-dir|--label|--commit|--only|--sha|--base)
      (($# >= 2)) || die "gate.sh: $1 requires a value"
      case "$1" in
        --repo) repo=$2 ;;
        --run-dir) run_dir=$2 ;;
        --label) label=$2 ;;
        --commit) commit_message=$2 ;;
        --only) only_stages=$2; only_given=true ;;
        --sha) sha=$2 ;;
        --base) base=$2 ;;
      esac
      shift 2
      ;;
    --files)
      files_given=true
      shift
      (($#)) && [[ $1 != --* ]] || die 'gate.sh: --files requires at least one path'
      while (($#)) && [[ $1 != --* ]]; do
        # Split only at commas outside parentheses, so a note like "b.txt (new, 2 lines)" stays whole.
        file_parts=()
        file_part=''
        paren_depth=0
        file_arg=$1
        for ((char_index = 0; char_index < ${#file_arg}; char_index++)); do
          char=${file_arg:char_index:1}
          case $char in
            '(') paren_depth=$((paren_depth + 1)) ;;
            ')') if ((paren_depth > 0)); then paren_depth=$((paren_depth - 1)); fi ;;
          esac
          if [[ $char == ',' ]] && ((paren_depth == 0)); then
            file_parts+=("$file_part")
            file_part=''
          else
            file_part+=$char
          fi
        done
        file_parts+=("$file_part")
        for file_part in ${file_parts[@]+"${file_parts[@]}"}; do
          file_part="${file_part#"${file_part%%[![:space:]]*}"}"
          file_part="${file_part%"${file_part##*[![:space:]]}"}"
          [[ -n $file_part ]] && files+=("$file_part")
        done
        shift
      done
      ((${#files[@]})) || die 'gate.sh: --files requires at least one path'
      ;;
    --skip-tests)
      skip_tests=true
      shift
      ;;
    --no-stages)
      no_stages=true
      shift
      ;;
    --allow-empty)
      allow_empty=true
      shift
      ;;
    --print-mode)
      print_mode=true
      shift
      ;;
    *) die "gate.sh: unknown argument: $1" ;;
  esac
done

# Claude Code sets SANDBOX_RUNTIME only in sandboxed Bash calls; any value counts.
sandbox_message=''
if [[ -n ${SANDBOX_RUNTIME+x} ]] && ! $print_mode; then
  sandbox_message="gate.sh must run outside the Bash sandbox, and this call ran inside it. Run it again as one bare Bash call spelled exactly bash ~/.claude/skills/forge/scripts/gate.sh <args>: no cd prefix, pipe, redirect, 2>&1, ';' or '&&', with the ~/.claude path as written."
  printf '%s\n' "$sandbox_message" >&2
fi

all_stages='lint,typecheck,migrations,tests,semgrep'
if $only_given; then
  [[ -n $only_stages ]] || die 'gate.sh: --only requires at least one stage'
  IFS=',' read -r -a requested_stages <<<"$only_stages"
  ((${#requested_stages[@]})) || die 'gate.sh: --only requires at least one stage'
  for requested_stage in "${requested_stages[@]}"; do
    [[ ,$all_stages, == *",$requested_stage,"* ]] || die "gate.sh: unknown --only stage: $requested_stage"
  done
fi
if $no_stages; then
  $only_given && die 'gate.sh: --no-stages conflicts with --only'
  # Matches no stage name, so every stage is skipped and reported in `skipped`.
  only_stages='none'
fi

# A lint-only check (no --commit or --sha) needs no diff: it writes an empty one and is never reused.
lint_only=false
if $only_given && [[ -z $commit_message && -z $sha ]]; then
  lint_only=true
  for requested_stage in "${requested_stages[@]}"; do
    [[ $requested_stage == lint ]] || lint_only=false
  done
fi

stage_enabled() {
  [[ $reused != true ]] || return 1
  [[ -z $only_stages || ,$only_stages, == *",$1,"* ]]
}

if $print_mode; then
  if [[ -z $repo ]]; then
    repo=$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null) || die 'gate.sh: --print-mode needs --repo or a git working directory'
  fi
else
  [[ -n $repo ]] || die 'gate.sh: --repo is required'
  [[ -n $run_dir ]] || die 'gate.sh: --run-dir is required'
  [[ -n $label ]] || die 'gate.sh: --label is required'
  [[ $label =~ ^[A-Za-z0-9._-]+$ ]] || die 'gate.sh: --label contains unsupported characters'
  if [[ -n $base ]]; then
    [[ $base =~ ^[A-Za-z0-9._][A-Za-z0-9._/-]*$ ]] || die 'gate.sh: --base contains unsupported characters'
  fi
fi
if [[ -n $commit_message && $files_given != true ]]; then
  die 'gate.sh: --commit requires --files'
fi
if [[ -n $sha ]]; then
  [[ $sha =~ ^[0-9a-fA-F]{7,64}$ ]] || die 'gate.sh: --sha must be a commit id'
  [[ -z $commit_message ]] || die 'gate.sh: --sha conflicts with --commit'
  [[ $files_given == true ]] || die 'gate.sh: --sha requires --files'
fi

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd -P) || die 'gate.sh: cannot resolve script directory'
config_file="${GATE_CONFIG:-$script_dir/../forge.config.json}"
if [[ ! -f $config_file ]]; then
  $print_mode && { printf 'full\n'; exit 0; }
  die "gate.sh: missing config: $config_file"
fi

if [[ ! -d $repo ]]; then
  repo_candidates=("$repo")
  if [[ -n ${FORGE_WORKSPACE:-} ]]; then
    repo_candidates+=("$FORGE_WORKSPACE/$repo")
  fi
  config_workspace=$(python3 - "$config_file" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        workspace = json.load(handle).get("workspace", "")
except (OSError, json.JSONDecodeError) as exc:
    print(f"gate.sh: cannot read config: {exc}", file=sys.stderr)
    raise SystemExit(2)
print(workspace if isinstance(workspace, str) else "")
PY
  ) || exit 2
  if [[ -n $config_workspace ]]; then
    repo_candidates+=("$config_workspace/$repo")
  fi
  cwd_root=$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null) || cwd_root=''
  if [[ -n $cwd_root ]]; then
    repo_candidates+=("$(dirname "$cwd_root")/$repo")
  fi
  resolved_repo=''
  tried=''
  for candidate in "${repo_candidates[@]}"; do
    tried="${tried}${tried:+, }$candidate"
    if [[ -d $candidate ]]; then
      resolved_repo=$candidate
      break
    fi
  done
  [[ -n $resolved_repo ]] || die "gate.sh: repository not found: $repo; candidates tried: $tried"
  repo=$resolved_repo
fi

repo=$(cd "$repo" 2>/dev/null && pwd -P) || die "gate.sh: cannot open repository: $repo"
git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || die "gate.sh: not a git repository: $repo"
common_raw=$(git -C "$repo" rev-parse --git-common-dir 2>/dev/null) || die "gate.sh: cannot resolve repository metadata: $repo"
common_dir=$(python3 - "$repo" "$common_raw" <<'PY'
import os
import sys
path = sys.argv[2] if os.path.isabs(sys.argv[2]) else os.path.join(sys.argv[1], sys.argv[2])
print(os.path.realpath(path).replace(os.sep, "/"))
PY
) || die "gate.sh: cannot resolve repository metadata: $repo"
repo_git_dir=$(python3 - "$repo/.git" <<'PY'
import os
import sys
print(os.path.realpath(sys.argv[1]).replace(os.sep, "/"))
PY
) || die "gate.sh: cannot resolve repository metadata: $repo"
common_checkout=$(dirname "$common_dir")
worktree_detected=false
if [[ $common_dir != "$repo_git_dir" || $repo == */.claude/worktrees/* || -n $sha ]]; then
  worktree_detected=true
fi

entry_file=''
if ! $print_mode; then
  mkdir -p "$run_dir" 2>/dev/null || die "gate.sh: cannot create run directory: $run_dir"
  run_dir=$(cd "$run_dir" 2>/dev/null && pwd -P) || die "gate.sh: cannot open run directory: $run_dir"
  # Lets gate commands scope shared resources, such as a test database, to this run. The basename
  # alone repeats across runs, so a hash of the full path is kept; 40 chars fits Postgres names.
  run_dir_hash=$(python3 -c 'import hashlib, os, sys; print(hashlib.sha1(os.fsencode(sys.argv[1])).hexdigest()[:8])' "$run_dir") && [[ -n $run_dir_hash ]] || die 'gate.sh: cannot hash the run directory path'
  run_dir_base=${run_dir##*/}
  export FORGE_GATE_RUN_ID="${run_dir_base:0:31}-$run_dir_hash"

  state_prefix="$run_dir/.gate-$label"
  entry_file="$state_prefix-config.json"
  commands_file="$state_prefix-commands.nul"
  results_file="$state_prefix-results.tsv"
  files_file="$state_prefix-files.nul"
  trap 'rm -f "$state_prefix"-*' EXIT
  : >"$commands_file" || die "gate.sh: cannot write run directory: $run_dir"
  : >"$results_file" || die "gate.sh: cannot write run directory: $run_dir"
  : >"$files_file" || die "gate.sh: cannot write run directory: $run_dir"
fi

python3 - "$config_file" "$repo" "$common_checkout" "$worktree_detected" "$entry_file" "$print_mode" <<'PY'
import json
import os
import subprocess
import sys

config_path, repo, common_checkout, detected_raw, output_path, print_mode = sys.argv[1:]


def origin_url(path):
    try:
        completed = subprocess.run(
            ["git", "-C", path, "remote", "get-url", "origin"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            check=True,
            text=True,
        )
    except (subprocess.CalledProcessError, OSError):
        return None
    url = completed.stdout.strip()
    if url.endswith(".git"):
        url = url[: -len(".git")]
    return url
try:
    with open(config_path, encoding="utf-8") as handle:
        config = json.load(handle)
except (OSError, json.JSONDecodeError) as exc:
    print(f"gate.sh: cannot read config: {exc}", file=sys.stderr)
    raise SystemExit(2)

entries = {
    os.path.realpath(os.path.expanduser(path)): entry
    for path, entry in config.get("gate", {}).items()
}
repo_real = os.path.realpath(repo)
common_real = os.path.realpath(common_checkout)
matched_path = common_real if common_real in entries else repo_real if repo_real in entries else None
prefix_fallback = False
if matched_path is None:
    repo_name = os.path.basename(repo_real)
    repo_origin = origin_url(repo_real)
    if repo_origin is not None:
        for path in entries:
            if repo_name.startswith(f"{os.path.basename(path)}-"):
                candidate_origin = origin_url(path)
                if candidate_origin is not None and candidate_origin == repo_origin:
                    matched_path = path
                    prefix_fallback = True
                    break
if print_mode == "true":
    # A repo with no usable entry gets the default mode, so callers run their checks.
    entry = entries.get(matched_path) if matched_path is not None else None
    mode = entry.get("mode", "full") if isinstance(entry, dict) else "full"
    print(mode if mode in {"full", "none"} else "full")
    raise SystemExit(0)
if matched_path is None:
    print(f"gate.sh: unknown repository: {repo}", file=sys.stderr)
    raise SystemExit(2)

entry = entries[matched_path]
if not isinstance(entry, dict):
    print(f"gate.sh: incomplete gate config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
mode = entry.get("mode", "full")
if mode not in {"full", "none"}:
    print(f"gate.sh: invalid gate mode for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
required = {"tests", "lint", "typecheck", "migrations", "testPathRules", "semgrep"}
if mode == "full" and not required.issubset(entry):
    print(f"gate.sh: incomplete gate config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
if mode == "none":
    entry = {
        **entry,
        "tests": "",
        "lint": "",
        "typecheck": "",
        "migrations": "",
        "testPathRules": [],
        "semgrep": False,
        "format": "",
        "formatExtensions": [],
    }
format_command = entry.get("format", "")
if not isinstance(format_command, str):
    print(f"gate.sh: invalid format config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
if format_command:
    if "<paths>" not in format_command:
        print(f"gate.sh: format command must contain <paths> for repository: {repo}", file=sys.stderr)
        raise SystemExit(2)
    format_extensions = entry.get("formatExtensions")
    if not isinstance(format_extensions, list) or not format_extensions or not all(
        isinstance(extension, str) and extension for extension in format_extensions
    ):
        print(f"gate.sh: format needs a non-empty formatExtensions list for repository: {repo}", file=sys.stderr)
        raise SystemExit(2)
env = entry.get("env", {})
if not isinstance(env, dict) or not all(isinstance(key, str) and isinstance(value, str) for key, value in env.items()):
    print(f"gate.sh: invalid env config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
setup = entry.get("setup", "")
if not isinstance(setup, str):
    print(f"gate.sh: invalid setup config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
env_files = entry.get("envFiles", [])
if not isinstance(env_files, list) or not all(
    isinstance(path, str)
    and path
    and not os.path.isabs(path)
    and ".." not in path.replace("\\", "/").split("/")
    for path in env_files
):
    print(f"gate.sh: invalid envFiles config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
local_only = entry.get("localOnly", [])
if not isinstance(local_only, list) or not all(isinstance(pattern, str) and pattern for pattern in local_only):
    print(f"gate.sh: invalid localOnly config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
test_file_infixes = entry.get("testFileInfixes", [])
if not isinstance(test_file_infixes, list) or not all(
    isinstance(infix, str) and infix.startswith(".") and len(infix) > 1 and "/" not in infix
    for infix in test_file_infixes
):
    print(f"gate.sh: invalid testFileInfixes config for repository: {repo}", file=sys.stderr)
    raise SystemExit(2)
for rule in entry["testPathRules"]:
    if "command" in rule and not isinstance(rule["command"], str):
        print(f"gate.sh: invalid testPathRules command for repository: {repo}", file=sys.stderr)
        raise SystemExit(2)

worktree_mode = detected_raw == "true" or prefix_fallback or "/.claude/worktrees/" in repo_real
selected = dict(entry)
overrides = entry.get("worktree")
overrides_applied = worktree_mode and isinstance(overrides, dict)
if overrides_applied:
    for key in ("tests", "lint", "typecheck", "migrations"):
        if key in overrides:
            selected[key] = overrides[key]
selected["_worktreeMode"] = worktree_mode
selected["_worktreeOverridesApplied"] = overrides_applied
with open(output_path, "w", encoding="utf-8") as handle:
    json.dump(selected, handle)
PY
config_status=$?
((config_status == 0)) || exit 2
$print_mode && exit 0

config_value() {
  python3 - "$entry_file" "$1" "${2-}" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as handle:
    value = json.load(handle).get(sys.argv[2], sys.argv[3])
if isinstance(value, bool):
    print("true" if value else "false")
elif isinstance(value, list):
    print(json.dumps(value, separators=(",", ":")))
elif isinstance(value, dict):
    print(json.dumps(value, separators=(",", ":")))
else:
    print(value)
PY
}

# localOnly paths are never run files: they are left out of the diff and of --commit staging.
local_only=$(config_value localOnly '[]') || die 'gate.sh: cannot read localOnly config'
exclude_args=()
while IFS= read -r -d '' pattern; do
  exclude_args+=(--exclude "$pattern")
done < <(python3 -c 'import json, sys; sys.stdout.write("".join(p + "\0" for p in json.loads(sys.argv[1])))' "$local_only")

# origin/<base> comes first for a remote branch name other than HEAD, so a stale local base branch cannot widen the diff, as in run_context.py.
base_ref=''
base_sha=''
if [[ -n $base ]]; then
  if [[ $base != HEAD ]] && git -C "$repo" show-ref --verify --quiet "refs/remotes/origin/$base"; then
    base_ref="origin/$base"
  else
    base_ref=$base
  fi
  base_sha=$(git -C "$repo" merge-base "$base_ref" HEAD 2>/dev/null) && [[ -n $base_sha ]] \
    || die "gate.sh: no merge-base between $base_ref and HEAD in $repo"
fi

if $files_given; then
  if ((${#files[@]})); then
    for file in "${files[@]}"; do
      printf '%s\0' "$file" >>"$files_file"
    done
  fi
else
  python3 - "$repo" "$files_file" <<'PY'
import subprocess
import sys

repo, output_path = sys.argv[1:]
try:
    raw = subprocess.check_output(
        ["git", "-C", repo, "status", "--porcelain=v1", "-z", "--untracked-files=all"]
    )
except subprocess.CalledProcessError as exc:
    print(f"gate.sh: git status failed with exit {exc.returncode}", file=sys.stderr)
    raise SystemExit(2)

records = raw.split(b"\0")
paths = []
index = 0
while index < len(records):
    record = records[index]
    index += 1
    if len(record) < 4:
        continue
    status = record[:2]
    paths.append(record[3:])
    if b"R" in status or b"C" in status:
        index += 1
with open(output_path, "wb") as handle:
    for path in paths:
        handle.write(path + b"\0")
PY
  status_result=$?
  ((status_result == 0)) || exit 2
fi

# Drops .. paths and absolute paths outside the repository, then re-reads files.
filter_repo_paths() {
  python3 - "$repo" "$files_file" <<'PY'
import sys
from pathlib import Path

repo, files_path = sys.argv[1:]
repo_root = Path(repo).resolve()
with open(files_path, "rb") as handle:
    paths = [item for item in handle.read().split(b"\0") if item]
kept = []
for raw_path in paths:
    path = raw_path.decode("utf-8", "surrogateescape")
    candidate = Path(path)
    if not path or ".." in candidate.parts:
        continue
    try:
        if candidate.is_absolute():
            try:
                candidate = candidate.relative_to(repo_root)
            except ValueError:
                candidate = (candidate.parent.resolve() / candidate.name).relative_to(repo_root)
            if candidate == Path("."):
                continue
        (repo_root / candidate).resolve().relative_to(repo_root)
    except (OSError, RuntimeError, ValueError):
        continue
    kept.append(str(candidate).encode("utf-8", "surrogateescape"))
with open(files_path, "wb") as handle:
    for path in dict.fromkeys(kept):
        handle.write(path + b"\0")
PY
  filter_status=$?
  ((filter_status == 0)) || exit 2
  files=()
  while IFS= read -r -d '' file; do
    files+=("$file")
  done <"$files_file"
}
filter_repo_paths
# In --commit mode an empty list reaches the commit step, which reports it as nothing to commit.
if [[ $files_given == true && -z $commit_message ]] && ((${#files[@]} == 0)); then
  die 'gate.sh: every --files path was dropped (outside the repository or containing ..)'
fi
# An entry that names nothing makes every stage skip, so the gate would pass with nothing run.
# --commit mode reports such entries itself as `dropped`.
if [[ $files_given == true && -z $commit_message ]]; then
  missing_entries=$(python3 - "$repo" "$files_file" "$sha" <<'PY'
import os
import re
import subprocess
import sys

repo, files_path, sha = sys.argv[1:]
with open(files_path, "rb") as handle:
    entries = [item.decode("utf-8", "surrogateescape") for item in handle.read().split(b"\0") if item]


# Same lookup as the --commit step's path_location.
def path_location(path):
    if os.path.lexists(os.path.join(repo, path)):
        return "worktree"
    indexed = subprocess.run(
        ["git", "-C", repo, "ls-files", "--error-unmatch", "--", path],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    if indexed.returncode == 0:
        return "worktree"
    in_head = subprocess.run(
        ["git", "-C", repo, "ls-tree", "-r", "--name-only", "HEAD", "--", path],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
        check=False,
    )
    if in_head.returncode == 0 and in_head.stdout.strip():
        return "head"
    return None


# A phase gate passes every earlier phase's files, so a deletion can sit anywhere in history.
def in_history(path):
    for rev in ["HEAD"] + ([sha] if sha else []):
        logged = subprocess.run(
            ["git", "-C", repo, "log", "-1", "--format=%H", rev, "--", path],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            check=False,
        )
        if logged.returncode == 0 and logged.stdout.strip():
            return True
    return False


missing = []
resolved = []
for entry in entries:
    candidates = [entry]
    # Implementers sometimes annotate entries, as in "gone/ (3 files removed)".
    annotated = re.match(r"^(.*\S)\s+\([^()]*\)$", entry)
    if annotated:
        candidates.append(annotated.group(1))
    match = next((path for path in candidates if path_location(path) is not None or in_history(path)), None)
    if match is None:
        missing.append(entry)
    else:
        resolved.append(match)
with open(files_path, "wb") as handle:
    for path in dict.fromkeys(resolved):
        handle.write(path.encode("utf-8", "surrogateescape") + b"\0")
print(", ".join(missing))
PY
  ) || die 'gate.sh: cannot check --files entries'
  [[ -z $missing_entries ]] || die "gate.sh: --files entries match no file on disk, in the index, or in git history: $missing_entries (pass one path per argument or comma-separated)"
  files=()
  while IFS= read -r -d '' file; do
    files+=("$file")
  done <"$files_file"
fi

excluded_files_file="$state_prefix-excluded.json"
# Drops the run dir and localOnly paths, then re-reads files.
filter_excluded_paths() {
  printf '{"excluded": []}\n' >"$excluded_files_file" || die "gate.sh: cannot write run directory: $run_dir"
  python3 "$script_dir/run_context.py" filter-paths --repo "$repo" --run-dir "$run_dir" \
    ${exclude_args[@]+"${exclude_args[@]}"} --files-file "$files_file" >"$excluded_files_file" \
    || die 'gate.sh: cannot filter --files entries'
  files=()
  while IFS= read -r -d '' file; do
    files+=("$file")
  done <"$files_file"
}
filter_excluded_paths
# A clean tree with --base gates the branch's files, so a committed branch is not passed with nothing run.
if [[ $files_given != true && -n $base_sha ]] && ((${#files[@]} == 0)); then
  git -C "$repo" diff --name-only -z "$base_sha" HEAD >"$files_file" || die 'gate.sh: git diff failed'
  files_from_base=true
  filter_repo_paths
  filter_excluded_paths
fi
if [[ $files_given == true && -z $commit_message ]] && ((${#files[@]} == 0)); then
  die 'gate.sh: every --files path was excluded (localOnly patterns or the run dir)'
fi

diff_command=(python3 "$script_dir/run_context.py" diff --run-dir "$run_dir" --repo "$repo" --label "$label")
if [[ -n $base ]]; then
  diff_command+=(--base "$base")
fi
if ((${#exclude_args[@]})); then
  diff_command+=("${exclude_args[@]}")
fi
if ((${#files[@]})); then
  diff_command+=(--files "${files[@]}")
fi
if $lint_only; then
  : >"$run_dir/gate-$label.diff"
else
  "${diff_command[@]}" >/dev/null || die 'gate.sh: cannot build diff'
fi

gate_checkout=''
semgrep_base_rev=HEAD
# Base-diff files are committed, so Semgrep compares them with the merge-base, not with HEAD.
$files_from_base && semgrep_base_rev=$base_sha
if [[ -n $sha ]]; then
  git -C "$repo" cat-file -e "$sha^{commit}" 2>/dev/null || die "gate.sh: unknown commit: $sha"
  gate_checkout="$run_dir/gate-checkout"
  checkout_log="$run_dir/gate-$label-checkout.log"
  git -C "$repo" worktree prune >"$checkout_log" 2>&1 || die "gate.sh: git worktree prune failed; see $checkout_log"
  reuse_checkout=false
  if [[ -d $gate_checkout ]]; then
    checkout_top=$(git -C "$gate_checkout" rev-parse --show-toplevel 2>/dev/null) || checkout_top=''
    checkout_common=$(git -C "$gate_checkout" rev-parse --git-common-dir 2>/dev/null) || checkout_common=''
    if [[ -n $checkout_top && -n $checkout_common ]]; then
      reuse_checkout=$(python3 - "$gate_checkout" "$checkout_top" "$checkout_common" "$common_dir" <<'PY'
import os
import sys

checkout, top, common, repo_common = sys.argv[1:]
common = common if os.path.isabs(common) else os.path.join(checkout, common)
same_checkout = os.path.realpath(top) == os.path.realpath(checkout)
print("true" if same_checkout and os.path.realpath(common) == os.path.realpath(repo_common) else "false")
PY
      ) || reuse_checkout=false
    fi
  fi
  # One checkout per run: moving it between SHAs keeps installed dependencies.
  if [[ $reuse_checkout == true ]]; then
    git -C "$gate_checkout" checkout --force --detach "$sha" >>"$checkout_log" 2>&1 \
      || die "gate.sh: cannot move gate checkout to $sha; see $checkout_log"
  else
    if [[ -e $gate_checkout ]]; then
      find "$gate_checkout" -mindepth 1 -delete && rmdir "$gate_checkout" \
        || die "gate.sh: cannot remove stale gate checkout: $gate_checkout"
    fi
    git -C "$repo" worktree add --detach "$gate_checkout" "$sha" >>"$checkout_log" 2>&1 \
      || die "gate.sh: cannot create gate checkout at $sha; see $checkout_log"
  fi
  python3 - "$entry_file" "$repo" "$gate_checkout" "$sha" <<'PY'
import json
import shutil
import subprocess
import sys
from pathlib import Path

entry_path, source, target, sha = sys.argv[1:]
with open(entry_path, encoding="utf-8") as handle:
    env_files = json.load(handle).get("envFiles", [])
for relative in env_files:
    # A tracked copy from the primary worktree would replace the committed version being gated.
    tracked = subprocess.run(
        ["git", "-C", source, "ls-files", "--error-unmatch", "--", f":(literal){relative}"],
        capture_output=True,
    ).returncode == 0
    in_commit = subprocess.run(
        ["git", "-C", source, "cat-file", "-e", f"{sha}:./{relative}"],
        capture_output=True,
    ).returncode == 0
    if tracked or in_commit:
        where = f"tracked in {source}" if tracked else f"present in commit {sha}"
        print(f"gate.sh: envFiles entry {relative} is {where}; envFiles may list only untracked files", file=sys.stderr)
        raise SystemExit(2)
    origin = Path(source) / relative
    if not origin.is_file():
        continue
    destination = Path(target) / relative
    try:
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(origin, destination)
    except OSError as exc:
        print(f"gate.sh: cannot copy envFiles entry {relative}: {exc.strerror}", file=sys.stderr)
        raise SystemExit(2)
PY
  (( $? == 0 )) || exit 2
  # Semgrep compares against the merge-base with the base branch, since HEAD in the checkout is the SHA itself.
  semgrep_base_rev="$sha^"
  if [[ -n $base_ref ]]; then
    sha_merge_base=$(git -C "$repo" merge-base "$base_ref" "$sha" 2>/dev/null) && [[ -n $sha_merge_base ]] \
      && semgrep_base_rev=$sha_merge_base
  fi
  repo=$gate_checkout
fi

timeout_for() {
  python3 - "$entry_file" "$1" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as handle:
    config = json.load(handle)
default = 900 if sys.argv[2] == "tests" else 300
print(config.get("timeoutSeconds", {}).get(sys.argv[2], default))
PY
}

record_command() {
  printf '%s\0' "$1" >>"$commands_file"
}

repo_command_prefix=$(python3 - "$entry_file" <<'PY'
import json
import shlex
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    entry = json.load(handle)
parts = [f"export {key}={shlex.quote(value)}" for key, value in sorted(entry.get("env", {}).items())]
setup = entry.get("setup", "").strip()
if setup:
    parts.append(setup)
print("; ".join(parts))
PY
) || die 'gate.sh: cannot read repo command context'

wrap_repo_command() {
  if [[ -n $repo_command_prefix ]]; then
    printf '%s && %s' "$repo_command_prefix" "$1"
  else
    printf '%s' "$1"
  fi
}

# Git Bash (MINGW/MSYS): perl's alarm never fires, so use Git for Windows' coreutils
# /usr/bin/timeout by full path (System32 has an unrelated timeout.exe) and map its
# 124 (timed out) and 137 (killed after the grace period) to perl's 142.
run_with_timeout() {
  local timeout_seconds=$1
  local wrapped=$2
  case $(uname -s) in
    MINGW* | MSYS*)
      local status=0
      /usr/bin/timeout --kill-after=10 "$timeout_seconds" bash -c "$wrapped" || status=$?
      if ((status == 124 || status == 137)); then
        status=142
      fi
      return "$status"
      ;;
    *)
      perl -e 'alarm shift @ARGV; exec @ARGV' "$timeout_seconds" bash -c "$wrapped"
      ;;
  esac
}

case $(uname -s) in
  MINGW* | MSYS*)
    [[ -x /usr/bin/timeout ]] || die "gate.sh: /usr/bin/timeout is not executable; gate.sh on Windows needs Git for Windows' coreutils timeout"
    ;;
esac

run_tool() {
  local tool=$1
  local command=$2
  local timeout_seconds=$3
  local log="$run_dir/gate-$label-$tool.log"
  local log_name=${4:-$tool}
  log="$run_dir/gate-$label-$log_name.log"
  local result
  record_command "$command"
  local wrapped
  wrapped=$(wrap_repo_command "$command")
  (cd "$repo" && run_with_timeout "$timeout_seconds" "$wrapped") >"$log" 2>&1
  result=$?
  printf '%s\t%s\t%s\t%s\n' "$tool" "$result" "$timeout_seconds" "$log" >>"$results_file"
}

attempt_tool() {
  local tool=$1
  local command=$2
  local timeout_seconds=$3
  local log="$run_dir/gate-$label-$tool.log"
  record_command "$command"
  local wrapped
  wrapped=$(wrap_repo_command "$command")
  (cd "$repo" && run_with_timeout "$timeout_seconds" "$wrapped") >"$log" 2>&1
}

record_failure() {
  local tool=$1
  local summary=$2
  # Optional third argument names the log, so two failures of one tool keep separate logs.
  local log="$run_dir/gate-$label-${3:-$tool}.log"
  printf '%s\n' "$summary" >"$log"
  printf '%s\t1\t0\t%s\n' "$tool" "$log" >>"$results_file"
}

record_warning() {
  local tool=$1
  local summary=$2
  local log="$run_dir/gate-$label-$tool-warning.log"
  printf '%s\n' "$summary" >"$log"
  printf '%s\twarning\t0\t%s\n' "$tool" "$log" >>"$results_file"
}

[[ -z $sandbox_message ]] || record_warning sandbox "$sandbox_message"

run_configured_tool() {
  local tool=$1
  local command=$2
  local extensions_key=$3
  local paths_file=${4:-$files_file}
  local timeout_seconds
  local selected_file="$state_prefix-$tool-paths.nul"
  local selected=()
  local path_args=''
  local expanded
  local rest
  local extensions_label
  [[ -n $command ]] || return 0
  timeout_seconds=$(timeout_for "$tool") || die "gate.sh: cannot read $tool timeout"
  if [[ $command != *'<paths>'* ]]; then
    run_tool "$tool" "$command" "$timeout_seconds"
    return 0
  fi
  python3 - "$repo" "$entry_file" "$extensions_key" "$paths_file" "$selected_file" <<'PY'
import json
import os
import sys

repo, config_path, extensions_key, files_path, output_path = sys.argv[1:]
with open(config_path, encoding="utf-8") as handle:
    extensions = set(json.load(handle).get(extensions_key, []))
with open(files_path, "rb") as handle:
    files = [item.decode("utf-8", "surrogateescape") for item in handle.read().split(b"\0") if item]
with open(output_path, "wb") as handle:
    for path in files:
        if os.path.isfile(os.path.join(repo, path)) and os.path.splitext(path)[1].lower() in extensions:
            handle.write(path.encode("utf-8", "surrogateescape") + b"\0")
PY
  while IFS= read -r -d '' path; do
    selected+=("$path")
  done <"$selected_file"
  if ((${#selected[@]} == 0)); then
    extensions_label=$(python3 - "$entry_file" "$extensions_key" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as handle:
    extensions = [item.lstrip(".") for item in json.load(handle).get(sys.argv[2], [])]
print(f"*.{extensions[0]}" if len(extensions) == 1 else "*.{" + ",".join(extensions) + "}")
PY
)
    record_command "$tool skipped: no changed $extensions_label"
    return 0
  fi
  for path in "${selected[@]}"; do
    path_args+=" $(shell_quote "$path")"
  done
  path_args=${path_args# }
  # Pattern substitution keeps inner quotes under bash 3.2 and expands & under bash 5.2+.
  expanded=''
  rest=$command
  while [[ $rest == *'<paths>'* ]]; do
    expanded+="${rest%%<paths>*}$path_args"
    rest=${rest#*<paths>}
  done
  expanded+=$rest
  run_tool "$tool" "$expanded" "$timeout_seconds"
}

lint_command=$(config_value lint) || die 'gate.sh: cannot read lint config'
typecheck_command=$(config_value typecheck) || die 'gate.sh: cannot read typecheck config'
migrations_command=$(config_value migrations) || die 'gate.sh: cannot read migrations config'
tests_command=$(config_value tests) || die 'gate.sh: cannot read tests config'
create_db_arg=''
if ((${#files[@]})); then
  for changed_file in "${files[@]}"; do
    if [[ $changed_file == */migrations/*.py ]]; then
      create_db_arg=' --create-db'
      break
    fi
  done
fi
tests_command=${tests_command//<create-db>/$create_db_arg}
semgrep_enabled=$(config_value semgrep) || die 'gate.sh: cannot read semgrep config'
semgrep_config=$(config_value semgrepConfig auto) || die 'gate.sh: cannot read Semgrep config'
diff_exclude=$(config_value diffExclude '[]') || die 'gate.sh: cannot read diff exclude config'
worktree_mode=$(config_value _worktreeMode) || die 'gate.sh: cannot read worktree mode'
worktree_overrides=$(config_value _worktreeOverridesApplied) || die 'gate.sh: cannot read worktree config'

if [[ $worktree_mode == true && $no_stages != true ]]; then
  record_command 'mode: worktree'
  if [[ $worktree_overrides != true ]]; then
    worktree_warning='warning: worktree without worktree commands; docker forms may target the main checkout'
    record_command "$worktree_warning"
    if [[ "$tests_command $lint_command $typecheck_command $migrations_command" == *'docker exec'* ]]; then
      record_failure gate.sh "$worktree_warning" gate.sh-worktree
    fi
  fi
fi

# An empty selection would pass with no stage run, so it fails unless --allow-empty says it is expected.
if [[ $no_stages != true && $files_given != true && -z $commit_message ]] && ((${#files[@]} == 0)); then
  gate_mode=$(config_value mode full) || die 'gate.sh: cannot read gate mode'
  if [[ $gate_mode != none ]]; then
    if $allow_empty; then
      record_command 'no files selected (--allow-empty)'
    else
      record_failure gate.sh 'no files selected: no changed file is left to gate after the run-dir and localOnly filters (working tree, and the base diff when --base is given)' gate.sh-empty
      only_stages='none'
    fi
  fi
fi
$files_from_base && record_command "files: base diff $base_sha..HEAD"

# A passing result is reused only when HEAD, the base, the saved diff, the resolved config, the
# file list and the stage selection all match; anything missing or unequal runs the stages. --sha
# runs are left out because their saved diff is not the diff of the gated commit.
reuse_file=''
if [[ $no_stages != true && -z $sha && $lint_only != true ]]; then
  reuse_file="$state_prefix-reuse.json"
  reused_from=$(python3 - "$repo" "$run_dir" "$label" "$entry_file" "$files_file" "$only_stages" "$skip_tests" "$reuse_file" "$base_sha" <<'PY'
import glob
import hashlib
import json
import os
import subprocess
import sys

repo, run_dir, label, entry_path, files_path, only_raw, skip_tests, output_path, base_sha = sys.argv[1:]


def file_sha256(path):
    try:
        with open(path, "rb") as handle:
            return hashlib.sha256(handle.read()).hexdigest()
    except OSError:
        return ""


head = subprocess.run(
    ["git", "-C", repo, "rev-parse", "--verify", "HEAD"],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
    check=False,
)
with open(files_path, "rb") as handle:
    files = sorted(item for item in handle.read().split(b"\0") if item)
selection = ",".join(sorted(set(filter(None, only_raw.split(","))))) or "all"
if skip_tests == "true":
    selection += ",skip-tests"
key = {
    "head": head.stdout.strip() if head.returncode == 0 else "",
    "baseSha": base_sha,
    "diffSha256": file_sha256(os.path.join(run_dir, f"gate-{label}.diff")),
    "configSha256": file_sha256(entry_path),
    "filesSha256": hashlib.sha256(b"\0".join(files)).hexdigest(),
    "stageSelection": selection,
}
stored = {name: value for name, value in key.items() if value}
source = ""
if len(stored) == len(key):
    for path in sorted(glob.glob(os.path.join(glob.escape(run_dir), "gate-*.json"))):
        try:
            with open(path, encoding="utf-8") as handle:
                candidate = json.load(handle)
        except (OSError, ValueError):
            continue
        if (
            isinstance(candidate, dict)
            and candidate.get("passed") is True
            and all(candidate.get(name) == value for name, value in key.items())
        ):
            source = os.path.basename(path)[len("gate-"):-len(".json")]
            break
if source:
    stored["reusedFrom"] = source
    # No stage runs on reuse, so the source's warnings are the only record of them.
    stored["warnings"] = candidate.get("warnings") or []
with open(output_path, "w", encoding="utf-8") as handle:
    json.dump(stored, handle)
print(source)
PY
  ) || die 'gate.sh: cannot compute the gate reuse key'
  if [[ -n $reused_from ]]; then
    reused=true
    : >"$commands_file"
    record_command "stages not run: reused the passing result of gate-$reused_from.json (same HEAD, base, diff, config, files and stage selection)"
  fi
fi

targets_file=$files_file
if stage_enabled lint || stage_enabled tests; then
  targets_file="$state_prefix-targets.nul"
  python3 - "$repo" "$files_file" "$targets_file" <<'PY'
import os
import subprocess
import sys

repo, files_path, output_path = sys.argv[1:]
with open(files_path, "rb") as handle:
    files = [item.decode("utf-8", "surrogateescape") for item in handle.read().split(b"\0") if item]
# Files that still import a deleted module break, and deleting a package can change how ruff
# sorts imports of a library with the same name, so importers of deleted paths are targets too.
modules = set()
stdlib_names = set(getattr(sys, "stdlib_module_names", ()))
for path in files:
    normalized = path.replace(os.sep, "/").removeprefix("./").rstrip("/")
    if os.path.lexists(os.path.join(repo, normalized)):
        continue
    parts = normalized.removesuffix(".py").split("/")
    for end in range(len(parts), 0, -1):
        if end < len(parts) and os.path.isdir(os.path.join(repo, *parts[:end])):
            break
        for start in range(end):
            name = parts[start:end]
            if all(part.isidentifier() for part in name) and not (start > 0 and name[0] in stdlib_names):
                modules.add(".".join(name))
importers = []
if modules:
    names = "|".join(sorted(name.replace(".", r"\.") for name in modules))
    pattern = rf"^[[:space:]]*(from|import)[[:space:]]+({names})([^A-Za-z0-9_]|$)"
    # Relative imports (`from . import mod`) and parenthesized multi-line imports are not matched.
    from_patterns = [
        rf"^[[:space:]]*from[[:space:]]+{parent}[[:space:]]+import[[:space:]]+(.*[^A-Za-z0-9_])?{leaf}([^A-Za-z0-9_]|$)"
        for parent, leaf in (
            (base.replace(".", r"\."), leaf) for base, leaf in (n.rsplit(".", 1) for n in sorted(n for n in modules if "." in n))
        )
    ]
    found = subprocess.run(
        ["git", "-C", repo, "grep", "-l", "-E", *[arg for p in [pattern, *from_patterns] for arg in ("-e", p)], "--", "*.py"],
        capture_output=True,
        text=True,
        check=False,
    )
    if found.returncode not in (0, 1):
        print(f"gate.sh: git grep for importers failed: {found.stderr.strip()}", file=sys.stderr)
        raise SystemExit(2)
    importers = found.stdout.splitlines()
with open(output_path, "wb") as handle:
    for path in dict.fromkeys([*files, *importers]):
        handle.write(path.encode("utf-8", "surrogateescape") + b"\0")
PY
  targets_status=$?
  ((targets_status == 0)) || die 'gate.sh: cannot find importers of deleted paths'
fi
stage_enabled lint && run_configured_tool lint "$lint_command" lintExtensions "$targets_file"
stage_enabled typecheck && run_configured_tool typecheck "$typecheck_command" typecheckExtensions
if stage_enabled migrations && [[ -n $migrations_command ]]; then
  run_tool migrations "$migrations_command" "$(timeout_for migrations)"
fi

if ! stage_enabled tests; then
  :
elif $skip_tests; then
  record_command 'tests skipped'
elif [[ -z $tests_command ]]; then
  record_command 'tests skipped by config'
else
  test_commands_file="$state_prefix-test-commands.nul"
  python3 - "$repo" "$entry_file" "$targets_file" "$test_commands_file" "$tests_command" "$create_db_arg" <<'PY'
import fnmatch
import json
import os
import shlex
import sys

repo, config_path, files_path, output_path, default_command, create_db_arg = sys.argv[1:]
with open(config_path, encoding="utf-8") as handle:
    test_config = json.load(handle)
rules = test_config["testPathRules"]
root_tests_fallback = bool(test_config.get("rootTestsFallback", False))
test_file_infixes = test_config.get("testFileInfixes", [])
with open(files_path, "rb") as handle:
    files = [item.decode("utf-8", "surrogateescape") for item in handle.read().split(b"\0") if item]

source_suffixes = {".py", ".js", ".jsx", ".ts", ".tsx", ".vue"}
groups = {}


def add_target(command, target):
    targets = groups.setdefault(command.replace("<create-db>", create_db_arg), [])
    if target and target not in targets:
        targets.append(target)


for path in files:
    normalized = path.replace(os.sep, "/").removeprefix("./")
    full_path = os.path.join(repo, normalized)
    if not os.path.exists(full_path):
        continue
    in_tests = "/tests/" in f"/{normalized}/"
    name = os.path.basename(normalized)
    if in_tests or name.startswith("test_"):
        # pytest rejects a non-Python path (fixture JSON, snapshots) as "not found", and a helper module
        # (conftest.py, fakes) passed alone collects nothing. Both run their tests folder instead, whose
        # discovery still collects every module the repo's own pytest settings would.
        if os.path.isdir(full_path) or (
            normalized.endswith(".py") and (name.startswith("test_") or name.endswith("_test.py"))
        ):
            add_target(default_command, normalized)
        elif in_tests:
            parts = normalized.split("/")
            last_tests = len(parts) - 1 - parts[::-1].index("tests")
            add_target(default_command, "/".join(parts[: last_tests + 1]))
        continue
    if os.path.splitext(normalized)[1] not in source_suffixes:
        continue
    if test_file_infixes:
        root = os.path.splitext(normalized)[0]
        if any(root.endswith(infix) for infix in test_file_infixes):
            add_target(default_command, normalized)
            continue
        found = False
        for infix in test_file_infixes:
            for suffix in sorted(source_suffixes):
                candidate = root + infix + suffix
                if os.path.isfile(os.path.join(repo, candidate)):
                    add_target(default_command, candidate)
                    found = True
        if found:
            continue
    matched = False
    for rule in rules:
        pattern = str(rule.get("match", ""))
        if normalized.startswith(pattern) or fnmatch.fnmatch(normalized, pattern):
            target = str(rule.get("tests", "")).strip()
            if target.startswith("-k ") or (target and os.path.exists(os.path.join(repo, target))):
                add_target(str(rule.get("command", default_command)), target)
            matched = True
    if matched:
        continue
    parent = os.path.dirname(normalized)
    while parent not in ("", "."):
        candidate = os.path.join(parent, "tests")
        if os.path.isdir(os.path.join(repo, candidate)):
            add_target(default_command, candidate.replace(os.sep, "/"))
            break
        parent = os.path.dirname(parent)
    else:
        if root_tests_fallback and os.path.isdir(os.path.join(repo, "tests")):
            add_target(default_command, "tests")

repo_root = os.path.realpath(repo)


def repo_relative(target):
    if os.path.isabs(target):
        resolved = os.path.realpath(target)
        if resolved != repo_root and not resolved.startswith(repo_root + os.sep):
            return None
        target = os.path.relpath(resolved, repo_root)
    relative = os.path.normpath(target.replace(os.sep, "/")).replace(os.sep, "/")
    if relative == ".." or relative.startswith("../"):
        return None
    return relative


# pytest narrows collection to the file when given a folder and a file inside it, so keep only the folder.
for command, targets in groups.items():
    paths = [repo_relative(target) for target in targets if not target.startswith("-k ")]
    covering = [path for path in paths if path is not None]
    kept = []
    for target in targets:
        if target.startswith("-k "):
            kept.append(target)
            continue
        relative = repo_relative(target)
        if relative is None:
            if target not in kept:
                kept.append(target)
            continue
        if relative in kept:
            continue
        if any(other != relative and (other == "." or relative.startswith(other + "/")) for other in covering):
            continue
        kept.append(relative)
    groups[command] = kept

with open(output_path, "wb") as handle:
    for command, targets in groups.items():
        path_args = []
        for target in targets:
            if target.startswith("-k "):
                path_args.extend(["-k", target[3:]])
            else:
                path_args.append(target)
        paths = " ".join(shlex.quote(item) for item in path_args)
        expanded = command.replace("<paths>", paths)
        handle.write(expanded.encode("utf-8", "surrogateescape") + b"\0")
PY
  target_status=$?
  ((target_status == 0)) || die 'gate.sh: cannot select targeted tests'
  test_commands=()
  while IFS= read -r -d '' test_command; do
    test_commands+=("$test_command")
  done <"$test_commands_file"
  if ((${#test_commands[@]} == 0)); then
    record_command 'tests skipped: no matching targeted tests'
  else
    test_index=0
    for test_command in "${test_commands[@]}"; do
      ((test_index += 1))
      run_tool tests "$test_command" "$(timeout_for tests)" "tests-$test_index"
    done
  fi
fi

semgrep_files=()
if ((${#files[@]})); then
  for file in "${files[@]}"; do
    [[ -f "$repo/$file" ]] && semgrep_files+=("$file")
  done
fi
semgrep_bin="${GATE_SEMGREP_BIN:-semgrep}"
if stage_enabled semgrep && [[ $semgrep_enabled == true ]]; then
  if ! command -v "$semgrep_bin" >/dev/null 2>&1; then
    record_failure semgrep "semgrep is enabled for this repository but '$semgrep_bin' is not installed. Install it, or set \"semgrep\": false in this repository's forge.config.json entry."
  elif ((${#semgrep_files[@]} == 0)); then
    record_command 'semgrep skipped: no changed files'
  else
    if [[ $semgrep_config != auto && $semgrep_config != p/* && $semgrep_config != r/* && $semgrep_config != /* && -e "$repo/$semgrep_config" ]]; then
      semgrep_config=$(python3 -c "import os,sys; print(os.path.realpath(sys.argv[1]))" "$repo/$semgrep_config")
    fi
    semgrep_paths=''
    semgrep_base_paths=''
    semgrep_base_dir="$run_dir/gate-$label-semgrep-base"
    semgrep_current_json="$run_dir/gate-$label-semgrep-current.json"
    semgrep_base_json="$run_dir/gate-$label-semgrep-base.json"
    semgrep_new_json="$run_dir/gate-$label-semgrep-new.json"
    mkdir -p "$semgrep_base_dir" || die 'gate.sh: cannot create Semgrep baseline directory'
    find "$semgrep_base_dir" -mindepth 1 -delete || die 'gate.sh: cannot clear Semgrep baseline directory'
    for file in "${semgrep_files[@]}"; do
      semgrep_paths+=" $(shell_quote "$file")"
      if git -C "$repo" cat-file -e "$semgrep_base_rev:$file" 2>/dev/null; then
        mkdir -p "$semgrep_base_dir/$(dirname "$file")" || die 'gate.sh: cannot create Semgrep baseline path'
        git -C "$repo" show "$semgrep_base_rev:$file" >"$semgrep_base_dir/$file" || die "gate.sh: cannot read $semgrep_base_rev:$file"
        semgrep_base_paths+=" $(shell_quote "$file")"
      fi
    done
    semgrep_paths=${semgrep_paths# }
    semgrep_base_paths=${semgrep_base_paths# }
    registry_command="$(shell_quote "$semgrep_bin") --json --quiet --config $(shell_quote "$semgrep_config") $semgrep_paths >$(shell_quote "$semgrep_current_json")"
    registry_status=0
    attempt_tool semgrep-registry "$registry_command" 120 || registry_status=$?
    semgrep_log="$run_dir/gate-$label-semgrep-registry.log"
    semgrep_use_inline=false
    if ((registry_status <= 1)) && [[ -n $semgrep_base_paths ]]; then
      registry_base_command="cd $(shell_quote "$semgrep_base_dir") && $(shell_quote "$semgrep_bin") --json --quiet --config $(shell_quote "$semgrep_config") $semgrep_base_paths >$(shell_quote "$semgrep_base_json")"
      registry_base_status=0
      attempt_tool semgrep-registry-base "$registry_base_command" 120 || registry_base_status=$?
      ((registry_base_status <= 1)) || semgrep_use_inline=true
    elif ((registry_status > 1)); then
      semgrep_use_inline=true
    else
      printf '{"results":[]}\n' >"$semgrep_base_json"
    fi
    if $semgrep_use_inline; then
      record_command 'semgrep: registry unavailable, inline rules only'
      semgrep_rules="$state_prefix-semgrep-rules.json"
      python3 - "$semgrep_rules" <<'PY'
import json
import sys

rules = {
    "rules": [
        {
            "id": "forge-security-hardcoded-private-key",
            "languages": ["generic"],
            "message": "Private key material must not be committed",
            "severity": "ERROR",
            "pattern-regex": "-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----",
        },
        {
            "id": "forge-python-eval",
            "languages": ["python"],
            "message": "Avoid eval on application input",
            "severity": "WARNING",
            "pattern": "eval(...)",
        },
    ]
}
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump(rules, handle)
PY
      inline_command="$(shell_quote "$semgrep_bin") --json --quiet --config $(shell_quote "$semgrep_rules") $semgrep_paths >$(shell_quote "$semgrep_current_json")"
      inline_status=0
      attempt_tool semgrep "$inline_command" 120 || inline_status=$?
      semgrep_log="$run_dir/gate-$label-semgrep.log"
      if ((inline_status <= 1)) && [[ -n $semgrep_base_paths ]]; then
        inline_base_command="cd $(shell_quote "$semgrep_base_dir") && $(shell_quote "$semgrep_bin") --json --quiet --config $(shell_quote "$semgrep_rules") $semgrep_base_paths >$(shell_quote "$semgrep_base_json")"
        inline_base_status=0
        attempt_tool semgrep-base "$inline_base_command" 120 || inline_base_status=$?
        ((inline_base_status <= 1)) || inline_status=$inline_base_status
      elif ((inline_status <= 1)); then
        printf '{"results":[]}\n' >"$semgrep_base_json"
      fi
      if ((inline_status > 1)); then
        printf '%s\t%s\t120\t%s\n' semgrep "$inline_status" "$semgrep_log" >>"$results_file"
        continue_semgrep=false
      else
        continue_semgrep=true
      fi
    else
      continue_semgrep=true
    fi
    if $continue_semgrep; then
      semgrep_comparison="$state_prefix-semgrep-comparison.txt"
      if python3 - "$semgrep_current_json" "$semgrep_base_json" "$semgrep_new_json" "$repo" "$semgrep_base_dir" "$semgrep_comparison" <<'PY'
import collections
import fnmatch
import json
import os
import sys

current_path, baseline_path, new_path, repo, baseline_dir, comparison_path = sys.argv[1:]


def load_results(path):
    with open(path, encoding="utf-8") as handle:
        document = json.load(handle)
    return document.get("results", [])


def relative_path(path, root):
    if os.path.isabs(path):
        path = os.path.relpath(path, root)
    path = path.replace(os.sep, "/")
    return path[2:] if path.startswith("./") else path


def finding_key(finding, root):
    extra = finding.get("extra") or {}
    lines = " ".join(str(extra.get("lines", "")).split())
    return finding.get("check_id", ""), relative_path(finding.get("path", ""), root), lines


current = load_results(current_path)
baseline = load_results(baseline_path)
baseline_counts = collections.Counter(finding_key(finding, baseline_dir) for finding in baseline)
new_findings = []
pre_existing = 0
for finding in current:
    key = finding_key(finding, repo)
    if baseline_counts[key]:
        baseline_counts[key] -= 1
        pre_existing += 1
    else:
        new_findings.append(finding)


def is_test_path(path):
    parts = path.split("/")
    name = os.path.basename(path)
    return (
        any(part in {"tests", "test", "e2e"} for part in parts[:-1])
        or name.startswith("test_") and name.endswith(".py")
        or name.endswith("_test.py")
        or fnmatch.fnmatch(name, "*.spec.*")
        or fnmatch.fnmatch(name, "*.test.*")
    )


blocking = []
warning_findings = []
for finding in new_findings:
    check_id = str(finding.get("check_id", ""))
    path = relative_path(finding.get("path", ""), repo)
    severity = str((finding.get("extra") or {}).get("severity", "")).upper()
    if severity == "ERROR" and "security" in check_id.lower() and not is_test_path(path):
        blocking.append(finding)
    else:
        warning_findings.append(finding)

with open(new_path, "w", encoding="utf-8") as handle:
    json.dump({"results": new_findings}, handle, ensure_ascii=True, separators=(",", ":"))
    handle.write("\n")

with open(comparison_path, "w", encoding="utf-8") as handle:
    handle.write(
        f"{len(current)} {pre_existing} {len(new_findings)} "
        f"{len(blocking)} {len(warning_findings)}\n"
    )
    for category, findings in (("BLOCK", blocking), ("WARN", warning_findings)):
        for finding in findings[:15]:
            check_id = finding.get("check_id", "")
            path = relative_path(finding.get("path", ""), repo)
            line = (finding.get("start") or {}).get("line", "?")
            handle.write(f"{category}\t{check_id} {path}:{line}\n")
PY
      then
        read -r semgrep_total semgrep_pre_existing semgrep_new semgrep_blocking semgrep_warnings <"$semgrep_comparison"
        record_command "semgrep: $semgrep_total findings, $semgrep_pre_existing pre-existing at HEAD, $semgrep_new new"
        if ((semgrep_blocking > 0)); then
          semgrep_failure=$(sed -n $'s/^BLOCK\t//p' "$semgrep_comparison")
          record_failure semgrep "$semgrep_failure"
        else
          printf '%s\t0\t120\t%s\n' semgrep "$semgrep_log" >>"$results_file"
        fi
        if ((semgrep_warnings > 0)); then
          semgrep_warning=$(sed -n $'s/^WARN\t//p' "$semgrep_comparison")
          record_warning semgrep "$semgrep_warning"
        fi
      else
        record_failure semgrep 'semgrep: could not compare current findings with HEAD'
      fi
    fi
  fi
fi

result_path="$run_dir/gate-$label.json"
diff_path="$run_dir/gate-$label.diff"
# Only a --no-stages --commit run formats: one that ran stages must commit what it checked.
format_command=''
format_extensions='[]'
format_timeout=300
if [[ $no_stages == true && -n $commit_message ]]; then
  format_command=$(config_value format '') || die 'gate.sh: cannot read format config'
  format_extensions=$(config_value formatExtensions '[]') || die 'gate.sh: cannot read formatExtensions config'
  format_timeout=$(timeout_for format) || die 'gate.sh: cannot read format timeout'
fi
GATE_FORMAT_COMMAND=$format_command \
GATE_FORMAT_EXTENSIONS=$format_extensions \
GATE_FORMAT_PREFIX=$repo_command_prefix \
GATE_FORMAT_TIMEOUT=$format_timeout \
GATE_FORMAT_LOG="$run_dir/gate-$label-format.log" \
python3 - "$repo" "$files_given" "$files_file" "$commands_file" "$results_file" "$result_path" "$diff_path" "$diff_exclude" "$commit_message" "$only_stages" "$gate_checkout" "$reuse_file" "$excluded_files_file" <<'PY'
import fnmatch
import json
import os
import re
import shlex
import signal
import subprocess
import sys

(
    repo,
    files_given_raw,
    files_path,
    commands_path,
    results_path,
    result_path,
    diff_path,
    diff_exclude_raw,
    commit_message,
    only_stages_raw,
    gate_checkout,
    reuse_path,
    excluded_files_path,
) = sys.argv[1:]
files_given = files_given_raw == "true"
diff_exclude = json.loads(diff_exclude_raw)
if not isinstance(diff_exclude, list):
    diff_exclude = []
with open(files_path, "rb") as handle:
    files = [item.decode("utf-8", "surrogateescape") for item in handle.read().split(b"\0") if item]
with open(commands_path, "rb") as handle:
    commands = [item.decode("utf-8", "replace") for item in handle.read().split(b"\0") if item]

failures = []
warnings = []
checkout_prefix = gate_checkout.rstrip("/") + "/" if gate_checkout else ""


def repository_relative(text):
    # Fixers work in the primary worktree, so gate-checkout paths must not reach them.
    return text.replace(checkout_prefix, "") if checkout_prefix else text


def failure_location(tool, log_text):
    if tool == "tests":
        failed = re.search(r"^FAILED\s+([^:\s]+)::", log_text, re.MULTILINE)
        if failed:
            file = failed.group(1)
            traceback = re.search(rf"^{re.escape(file)}:(\d+):", log_text, re.MULTILINE)
            return file, int(traceback.group(1)) if traceback else None
    location = re.search(
        r"(?:^|\s)([A-Za-z0-9_./-]+\.[A-Za-z0-9]+):(\d+)(?::\d+)?(?::|\s|$)",
        log_text,
        re.MULTILINE,
    )
    if location:
        return location.group(1), int(location.group(2))
    return None, None


with open(results_path, encoding="utf-8") as handle:
    for row in handle:
        tool, status, timeout_seconds, log_path = row.rstrip("\n").split("\t", 3)
        if status == "0":
            continue
        if status == "warning":
            try:
                with open(log_path, encoding="utf-8", errors="replace") as log:
                    summary = repository_relative(log.read().strip())
            except OSError as exc:
                summary = f"warning log unavailable: {exc}"
            warnings.append({"tool": tool, "summary": summary[-2048:]})
            continue
        if status == "142":
            summary = f"timed out after {timeout_seconds} s"
            log_text = summary
        else:
            try:
                with open(log_path, encoding="utf-8", errors="replace") as log:
                    log_text = repository_relative(log.read())
                lines = log_text.splitlines(keepends=True)[-25:]
                while lines and lines[0].strip() in {"", "|"}:
                    lines.pop(0)
                summary = "".join(lines).strip()
            except OSError as exc:
                log_text = f"command exited {status}; log unavailable: {exc}"
                summary = f"command exited {status}; log unavailable: {exc}"
            if not summary:
                summary = f"command exited {status}"
        summary = summary[-2048:]
        file, line = failure_location(tool, log_text)
        failures.append({"tool": tool, "summary": summary, "file": file, "line": line})

all_stages = ["lint", "typecheck", "migrations", "tests", "semgrep"]
requested_stages = set(filter(None, only_stages_raw.split(",")))
skipped = [stage for stage in all_stages if requested_stages and stage not in requested_stages]
result = {
    "passed": not failures,
    "failures": failures,
    "warnings": warnings,
    "skipped": skipped,
    "commands": commands,
    "commit": None,
}
if files_given:
    result["files"] = files
    excluded = []
    for path in files:
        if any(fnmatch.fnmatch(path, pattern) for pattern in diff_exclude):
            excluded.append(path)
    result["diffExcluded"] = excluded
    with open(excluded_files_path, encoding="utf-8") as handle:
        result["excludedFiles"] = json.load(handle).get("excluded", [])

with open(diff_path, "rb") as handle:
    diff = handle.read()
result["diffPath"] = diff_path
result["diffBytes"] = len(diff)
if reuse_path:
    with open(reuse_path, encoding="utf-8") as handle:
        reuse = json.load(handle)
    result.update(reuse)
    if "warnings" in reuse:
        # The sandbox warning describes how this call ran, never the cached run.
        result["warnings"] = [item for item in result["warnings"] if item.get("tool") != "sandbox"] + [
            item for item in warnings if item["tool"] == "sandbox"
        ]

commit_error = ""
if not failures and commit_message:
    dropped = []
    result["commit"] = {"sha": None, "error": "", "dropped": dropped}

    def command_error(prefix, completed):
        detail = " ".join((completed.stderr or completed.stdout or "").split())
        return f"{prefix}: {detail or 'command failed'}"[:2048]

    branch = subprocess.run(
        ["git", "-C", repo, "branch", "--show-current"],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    if branch.returncode != 0:
        commit_error = command_error("cannot determine current branch", branch)
    branch_name = branch.stdout.strip()
    if not commit_error and branch_name in {"develop", "main", "master"}:
        commit_error = f"refusing to commit on protected branch {branch_name}"

    def path_location(path):
        if os.path.lexists(os.path.join(repo, path)):
            return "worktree"
        indexed = subprocess.run(
            ["git", "-C", repo, "ls-files", "--error-unmatch", "--", path],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        if indexed.returncode == 0:
            return "worktree"
        in_head = subprocess.run(
            ["git", "-C", repo, "ls-tree", "-r", "--name-only", "HEAD", "--", path],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            check=False,
        )
        if in_head.returncode == 0 and in_head.stdout.strip():
            return "head"
        return None

    # HEAD-only paths are deletions already staged with `git rm`; `git add` would reject them.
    stage_files = []
    head_only_files = []
    if not commit_error:
        for entry in files:
            path, location = entry, path_location(entry)
            if location is None:
                # Implementers sometimes annotate entries, as in "gone/ (3 files removed)".
                annotated = re.match(r"^(.*\S)\s+\([^()]*\)$", entry)
                if annotated:
                    path, location = annotated.group(1), path_location(annotated.group(1))
            if location is None:
                print(
                    f"gate.sh: dropped --files entry {entry}: matches no file on disk, in the index, or in HEAD",
                    file=sys.stderr,
                )
                dropped.append(entry)
                continue
            parts = path.replace("\\", "/").split("/")
            if ".envs" in parts or fnmatch.fnmatch(os.path.basename(path), "*.env*"):
                continue
            ignored = subprocess.run(
                ["git", "-C", repo, "check-ignore", "--quiet", "--", path],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )
            if ignored.returncode == 0:
                continue
            (head_only_files if location == "head" else stage_files).append(path)
        # A rerun after a deletion-only commit drops every entry, so HEAD adoption is still checked below.
        if not stage_files and not head_only_files and not dropped:
            commit_error = "no committable --files paths remain after safety filters"
    commit_paths = stage_files + head_only_files

    # The repo's formatter rewrites eligible files in place before staging; a failure only warns.
    format_command = os.environ.get("GATE_FORMAT_COMMAND", "")
    if not commit_error and format_command:
        format_extensions = {extension.lower() for extension in json.loads(os.environ["GATE_FORMAT_EXTENSIONS"])}
        repo_real = os.path.realpath(repo)
        eligible = []
        for path in stage_files:
            full = os.path.join(repo, path)
            if os.path.islink(full) or not os.path.isfile(full):
                continue
            if os.path.commonpath([repo_real, os.path.realpath(full)]) != repo_real:
                continue
            if os.path.splitext(path)[1].lower() in format_extensions:
                eligible.append(path)
        if eligible:
            format_log = os.environ["GATE_FORMAT_LOG"]
            format_timeout = int(os.environ["GATE_FORMAT_TIMEOUT"])
            expanded = format_command.replace("<paths>", " ".join(shlex.quote(path) for path in eligible))
            prefix = os.environ.get("GATE_FORMAT_PREFIX", "")
            wrapped = f"{prefix} && {expanded}" if prefix else expanded
            result["commands"].append(expanded)
            format_status = None
            format_error = ""
            try:
                with open(format_log, "wb") as log:
                    process = subprocess.Popen(
                        ["bash", "-c", wrapped],
                        cwd=repo,
                        stdout=log,
                        stderr=subprocess.STDOUT,
                        start_new_session=True,
                    )
                    try:
                        format_status = process.wait(timeout=format_timeout)
                    except subprocess.TimeoutExpired:
                        if hasattr(os, "killpg"):
                            try:
                                os.killpg(process.pid, signal.SIGKILL)
                            except ProcessLookupError:
                                pass
                        else:
                            process.kill()
                        process.wait()
            except OSError as exc:
                format_error = str(exc)
            if format_error:
                result["warnings"].append(
                    {"tool": "format", "summary": f"format command could not run: {format_error}"}
                )
            elif format_status is None:
                result["warnings"].append(
                    {"tool": "format", "summary": f"format command timed out after {format_timeout} s; see {format_log}"}
                )
            elif format_status != 0:
                result["warnings"].append(
                    {"tool": "format", "summary": f"format command exited {format_status}; see {format_log}"}
                )

    # -f stages a tracked file under an ignored folder; the filters above already skipped
    # untracked ignored paths. A folder entry gets no -f, which would stage the ignored files in it.
    def stage(paths):
        folders = [
            path for path in paths
            if os.path.isdir(os.path.join(repo, path)) and not os.path.islink(os.path.join(repo, path))
        ]
        file_entries = [path for path in paths if path not in folders]
        for flags, group in ((["-f"], file_entries), ([], folders)):
            if not group:
                continue
            added = subprocess.run(
                ["git", "-C", repo, "add", *flags, "--", *group],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                check=False,
            )
            if added.returncode != 0:
                return added
        return None

    if not commit_error and stage_files:
        staged = stage(stage_files)
        if staged is not None:
            commit_error = command_error("staging failed", staged)

    head_adopted = False
    if not commit_error:
        # With no paths, `git diff --cached` would inspect the whole index, so it is skipped.
        changed = subprocess.run(
            ["git", "-C", repo, "diff", "--cached", "--quiet", "--", *commit_paths],
            check=False,
        ) if commit_paths else None
        if changed is None or changed.returncode == 0:
            # A rerun after an interrupted report finds its own commit already at HEAD.
            head_subject = subprocess.run(
                ["git", "-C", repo, "log", "-1", "--format=%s"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                check=False,
            )
            if head_subject.returncode == 0 and head_subject.stdout.rstrip("\n") == commit_message:
                head_adopted = True
                print("gate.sh: nothing staged; HEAD already carries this commit message, reporting HEAD", file=sys.stderr)
            else:
                commit_error = "no staged changes to commit" if commit_paths else "no committable --files paths remain after safety filters"

    if not commit_error and not head_adopted:
        committed = subprocess.run(
            ["git", "-C", repo, "commit", "-m", commit_message, "--", *commit_paths],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
        if committed.returncode != 0:
            rewritten = subprocess.run(
                ["git", "-C", repo, "diff", "--quiet", "--", *commit_paths],
                check=False,
            )
            # A pre-commit hook that rewrote files fails the first attempt; stage its edits and retry once.
            if rewritten.returncode == 1 and stage_files:
                if stage(stage_files) is None:
                    committed = subprocess.run(
                        ["git", "-C", repo, "commit", "-m", commit_message, "--", *commit_paths],
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                        text=True,
                        check=False,
                    )
        if committed.returncode != 0:
            commit_error = command_error("commit failed", committed)

    sha = ""
    if not commit_error:
        resolved = subprocess.run(
            ["git", "-C", repo, "rev-parse", "HEAD"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
        if resolved.returncode != 0:
            commit_error = command_error("cannot read committed sha", resolved)
        else:
            sha = resolved.stdout.strip()

    result["commit"] = {
        "sha": None if commit_error else sha,
        "error": commit_error,
        "dropped": dropped,
    }

encoded = json.dumps(result, ensure_ascii=True, separators=(",", ":"))
with open(result_path, "w", encoding="utf-8") as handle:
    handle.write(encoded + "\n")
print(encoded)
if commit_error:
    print(f"gate.sh: {commit_error}", file=sys.stderr)
    raise SystemExit(2)
PY
final_status=$?
((final_status == 2)) && exit 2
((final_status == 0)) || die 'gate.sh: cannot build result JSON'
exit 0
