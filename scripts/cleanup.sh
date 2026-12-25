#!/usr/bin/env bash
# cleanup.sh <host> <task-id>
# Removes the worker's worktree, local branch, run files and tab after a merge.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -eq 2 ] || die "usage: cleanup.sh <host> <task-id>"
host="$1"; id="$2"
valid_id "$id"

remote_run "$host" "cleanup-$id" cleanup.sh "$id" "$REPO_DIR"

blocks="$STATE_DIR/blocks/$id"
if [ -f "$blocks" ]; then
  read -r bhost block < "$blocks"
  rex -S "$bhost" block close "$block" > /dev/null 2>&1 || true
  rm -f "$blocks"
fi
