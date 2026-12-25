#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/env.sh"
id="$1"; repo="$(expand_repo "$2")"
run="$HOME/.psmith/$id"

if is_running "$run"; then
  echo "task $id is still running on $(hostname); not cleaning up"; exit 75
fi
cd "$repo" || exit 66
wt="$(dirname "$repo")/wt/$(basename "$repo")-$id"
[ -d "$wt" ] && git worktree remove --force "$wt"
git worktree prune
git branch -q -D "task/$id" 2>/dev/null
rm -rf "$run"
echo "cleaned $id on $(hostname)"
