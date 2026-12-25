#!/usr/bin/env bash
# dispatch.sh <host> <task-id> [--no-wait]
# Starts a headless worker for .psmith/tasks/<task-id>.md in a new tab on the
# <host> Rex server.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -ge 2 ] || die "usage: dispatch.sh <host> <task-id> [--no-wait]"
host="$1"; id="$2"; mode="${3:-}"
valid_id "$id"

task="$STATE_DIR/tasks/$id.md"
[ -f "$task" ] || die "no task file at $task"

prompt="$(mktemp)"
trap 'rm -f "$prompt"' EXIT
sed -e "s|{{ID}}|$id|g" -e "s|{{REMOTE}}|$REMOTE|g" -e "s|{{MAIN}}|$MAIN|g" \
  "$SKILL_DIR/templates/worker-prompt.md" > "$prompt"
cat "$task" >> "$prompt"

out="$(remote_run "$host" "start-$id" start.sh "$id" "$REPO_DIR" "$REMOTE" "$MAIN")" || {
  status=$?
  echo "$out" >&2
  exit "$status"
}

rex cp "$prompt" "$host:.psmith/$id/prompt.md" > /dev/null || die "could not copy the prompt to $host"

name="$(sed -n '1s/^#[[:space:]]*//p' "$task")"
[ -n "$name" ] || name="$id"
sid="$(host_session "$host")" || die "rex host $host not reachable"
created="$(rex -S "$host" window new -s "$sid" "$name" --keep-open --focus=false --shell=none --json -- \
  bash -c 'exec bash "$HOME/.psmith/remote/worker.sh" "$@"' _ "$id" "$WORKER_MODEL" "$CLAUDE_FLAGS")" \
  || die "could not start the worker tab on $host"
block="$(printf '%s' "$created" | jq -r '.block_ids[0]')"
mkdir -p "$STATE_DIR/blocks"
printf '%s %s\n' "$host" "$block" > "$STATE_DIR/blocks/$id"
echo "started $id on $host in tab '$name' of session psmith ($block)"

[ "$mode" = "--no-wait" ] && exit 0
exec "$SKILL_DIR/scripts/wait.sh" "$host" "$id"
