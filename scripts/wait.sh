#!/usr/bin/env bash
# wait.sh <host> <task-id>
# Blocks until the worker for <task-id> on <host> exits, then prints its report.
# Exit code: the worker's exit code, or 124 on timeout.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -eq 2 ] || die "usage: wait.sh <host> <task-id>"
host="$1"; id="$2"
valid_id "$id"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fetch() { rex cp "$host:.psmith/$id/$1" "$tmp/$1" > /dev/null 2>&1; }

deadline=$(( $(date +%s) + WORKER_TIMEOUT_MIN * 60 ))
code=""
while :; do
  if fetch exit; then
    code="$(tr -d '[:space:]' < "$tmp/exit")"
    [ -n "$code" ] && break
  fi
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "TIMEOUT: $id on $host did not finish within ${WORKER_TIMEOUT_MIN} minutes"
    exit 124
  fi
  sleep "$POLL_SECONDS"
done

fetch result.md || : > "$tmp/result.md"
fetch stderr.log || : > "$tmp/stderr.log"

mkdir -p "$STATE_DIR/results"
out="$STATE_DIR/results/$id.md"
{
  cat "$tmp/result.md"
  echo
  echo '--- stderr (last 20 lines) ---'
  tail -n 20 "$tmp/stderr.log"
} > "$out"

cat "$out"
echo
echo "worker exit code: $code (report saved to $out)"
exit "$code"
