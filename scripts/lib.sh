#!/usr/bin/env bash
# Shared setup for the psmith scripts. Sourced, not run.

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

die() { echo "psmith: $*" >&2; exit 64; }

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" \
  || die "run this from inside the git repo you are orchestrating"

HOSTS=""; REPO_DIR=""; REMOTE="origin"; MAIN="main"
WORKER_MODEL="opus"; CLAUDE_FLAGS="--dangerously-skip-permissions"
TEST_CMD=""; POLL_SECONDS=20; WORKER_TIMEOUT_MIN=180; MAX_FIX_ROUNDS=2

# shellcheck disable=SC1091
[ -f "$SKILL_DIR/config.env" ] && . "$SKILL_DIR/config.env"
# shellcheck disable=SC1091
[ -f "$REPO_ROOT/.psmith.env" ] && . "$REPO_ROOT/.psmith.env"

# Default worker repo path: same place under the home directory as here.
# A leading "~/" is kept literal and expanded on the worker, because home
# directories differ between macOS and Linux.
if [ -z "$REPO_DIR" ]; then
  case "$REPO_ROOT" in
    "$HOME"/*) REPO_DIR="~/${REPO_ROOT#"$HOME"/}" ;;
    *)         REPO_DIR="$REPO_ROOT" ;;
  esac
fi

STATE_DIR="$REPO_ROOT/.psmith"

valid_id() {
  case "$1" in
    ""|*[!A-Za-z0-9._-]*) die "invalid task id '$1' (letters, digits, . _ - only)" ;;
  esac
}

command -v rex > /dev/null || die "rex not found on PATH"
command -v jq > /dev/null || die "jq not found on PATH"

host_session() {
  local host="$1" sid
  sid="$(rex -S "$host" ls --json 2> /dev/null \
    | jq -r '.sessions[] | select(.label == "psmith") | .session_id' 2> /dev/null | head -n 1)"
  if [ -z "$sid" ]; then
    sid="$(rex -S "$host" new psmith --window psmith --json 2> /dev/null | jq -r '.session_id' 2> /dev/null)"
  fi
  [ -n "$sid" ] && [ "$sid" != null ] || return 1
  printf '%s' "$sid"
}

remote_run() {
  local host="$1" name="$2" script="$3" sid status tmp
  shift 3
  sid="$(host_session "$host")" || { echo "FAIL rex host $host not reachable"; return 69; }
  rex -S "$host" run -s "$sid" --label "psmith $name" --shell=none --focus=false --json --wait -- \
    bash -c 'mkdir -p "$HOME/.psmith/out" && rm -f "$HOME/.psmith/out/$1.txt" "$HOME/.psmith/out/$1.status"' _ "$name" > /dev/null 2>&1 \
    || { echo "FAIL could not create ~/.psmith on $host"; return 69; }
  rex cp -r "$SKILL_DIR/scripts/remote" "$host:.psmith/" > /dev/null 2>&1 \
    || { echo "FAIL could not copy the psmith scripts to $host"; return 69; }
  rex -S "$host" run -s "$sid" --label "psmith $name" --shell=none --focus=false --json --wait -- \
    bash -c 'out="$HOME/.psmith/out/$1"; s="$HOME/.psmith/remote/$2"; shift 2; bash "$s" "$@" > "$out.txt" 2>&1; echo $? > "$out.status"' \
    _ "$name" "$script" "$@" > /dev/null 2>&1
  tmp="$(mktemp -d)"
  if rex cp "$host:.psmith/out/$name.status" "$tmp/status" > /dev/null 2>&1 \
    && rex cp "$host:.psmith/out/$name.txt" "$tmp/out" > /dev/null 2>&1; then
    cat "$tmp/out"
    status="$(tr -d '[:space:]' < "$tmp/status")"
  else
    echo "FAIL no output from $script on $host"
    status=1
  fi
  rm -rf "$tmp"
  return "$status"
}
