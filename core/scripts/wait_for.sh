#!/usr/bin/env bash
# Wait for one condition, then print `done` (exit 0) or `not yet` on timeout (exit 1).
# Usage: wait_for.sh [--timeout SECS] (--file PATH | --pid PID | --port PORT | --gone REGEX)
#   --file PATH   the path exists
#   --pid PID     the process has exited
#   --port PORT   a TCP connect to 127.0.0.1:PORT succeeds
#   --gone REGEX  no other process's command line matches REGEX (extended regex).
#                 Linux only, and never inside the Bash sandbox; use --pid or --file there.
# The default timeout is 270 s; re-run the call to wait longer. Exit 2 on bad usage.
# It never matches its own shell or another wait_for.sh run, so a pattern the
# waiting command contains does not keep it waiting.
set -euo pipefail

usage() {
  [[ -n ${1:-} ]] && echo "wait_for.sh: $1" >&2
  echo "usage: wait_for.sh [--timeout SECS] (--file PATH | --pid PID | --port PORT | --gone REGEX)" >&2
  exit 2
}

is_count() { [[ $1 =~ ^[0-9]+$ ]]; }

timeout_secs=270
mode=''
target=''
while [[ $# -gt 0 ]]; do
  case $1 in
    --timeout)
      [[ $# -ge 2 ]] || usage '--timeout needs a value'
      is_count "$2" || usage "--timeout takes whole seconds, got '$2'"
      timeout_secs=$((10#$2))
      shift 2
      ;;
    --file | --pid | --port | --gone)
      [[ -z $mode ]] || usage 'give exactly one of --file, --pid, --port, --gone'
      [[ $# -ge 2 ]] || usage "$1 needs a value"
      mode=${1#--}
      target=$2
      shift 2
      ;;
    -h | --help) usage ;;
    *) usage "unknown argument '$1'" ;;
  esac
done
[[ -n $mode ]] || usage 'give exactly one of --file, --pid, --port, --gone'

case $mode in
  file) [[ -n $target ]] || usage '--file needs a path' ;;
  pid) is_count "$target" || usage "--pid takes a process id, got '$target'" ;;
  port)
    is_count "$target" && ((10#$target >= 1 && 10#$target <= 65535)) || usage "--port takes 1-65535, got '$target'"
    ;;
  gone)
    # Claude Code sets SANDBOX_RUNTIME only in sandboxed Bash calls; any value counts.
    if [[ -n ${SANDBOX_RUNTIME+x} ]]; then
      usage '--gone cannot see other processes inside the Bash sandbox; wait with --pid or --file'
    fi
    [[ -r /proc/self/cmdline ]] || usage '--gone needs /proc (not on macOS); wait with --pid or --file'
    [[ -n $target ]] || usage '--gone needs a regex'
    grep_status=0
    grep -E -- "$target" </dev/null >/dev/null 2>&1 || grep_status=$?
    ((grep_status != 2)) || usage "invalid extended regex '$target'"
    ;;
esac

# Parent pid from /proc/<pid>/stat; the command name in field 2 may hold spaces
# or parentheses, so read the fields after its last ')'.
parent_of() {
  local stat rest state ppid
  { stat=$(<"/proc/$1/stat"); } 2>/dev/null || return 1
  rest=${stat##*) }
  read -r state ppid _ <<<"$rest"
  printf '%s' "$ppid"
}

pid_gone() {
  if [[ -d /proc/self ]]; then
    [[ -e /proc/$target ]] || return 0
    # A zombie has exited; its parent just has not reaped it yet.
    local stat
    { stat=$(<"/proc/$target/stat"); } 2>/dev/null || return 0
    [[ ${stat##*) } == Z* ]]
  else
    ! ps -p "$target" >/dev/null 2>&1
  fi
}

port_open() {
  local left=$1 bound=1
  if ((left < bound)); then bound=$left; fi
  ((bound > 0)) || return 1
  local probe='exec 3<>"/dev/tcp/127.0.0.1/$1"'
  if command -v timeout >/dev/null 2>&1; then
    timeout "$bound" bash -c "$probe" _ "$target" 2>/dev/null
  else
    perl -e 'alarm shift @ARGV; exec @ARGV' "$bound" bash -c "$probe" _ "$target" 2>/dev/null
  fi
}

# True when the argv names wait_for.sh as the program, or as the script after a shell.
runs_wait_for() {
  local argv0=${1##*/} argv1=${2:-}
  [[ $argv0 == wait_for.sh ]] && return 0
  case $argv0 in
    bash | sh | dash | zsh | ksh) [[ ${argv1##*/} == wait_for.sh ]] ;;
    *) return 1 ;;
  esac
}

nothing_matches() {
  local -A cmdlines=() excluded=()
  local -a waiters=($$)
  local dir pid line
  local -a args
  for dir in /proc/[0-9]*; do
    pid=${dir#/proc/}
    args=()
    mapfile -d '' args <"$dir/cmdline" 2>/dev/null || continue
    ((${#args[@]} > 0)) || continue # kernel threads and exited processes
    line="${args[*]}"
    cmdlines[$pid]=$line
    runs_wait_for "${args[0]}" "${args[1]:-}" && waiters+=("$pid")
  done
  # Exclude every waiter and its ancestors up to pid 1 (the shell that started it holds the regex too).
  for pid in "${waiters[@]}"; do
    while [[ -n $pid && $pid != 0 && -z ${excluded[$pid]:-} ]]; do
      excluded[$pid]=1
      [[ $pid == 1 ]] && break
      pid=$(parent_of "$pid") || break
    done
  done
  for pid in "${!cmdlines[@]}"; do
    [[ -n ${excluded[$pid]:-} ]] && continue
    [[ ${cmdlines[$pid]} =~ $target ]] && return 1
  done
  return 0
}

check() {
  case $mode in
    file) [[ -e $target ]] ;;
    pid) pid_gone ;;
    port) port_open "$1" ;;
    gone) nothing_matches ;;
  esac
}

end=$((SECONDS + timeout_secs))
while :; do
  left=$((end - SECONDS))
  if check "$left"; then
    echo done
    exit 0
  fi
  left=$((end - SECONDS))
  if ((left <= 0)); then
    echo 'not yet'
    exit 1
  fi
  sleep $((left < 2 ? left : 2))
done
