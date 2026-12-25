#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
id="$1"; repo="$(expand_repo "$2")"; remote="$3"; main="$4"
run="$HOME/.psmith/$id"

command -v claude >/dev/null || { echo "claude not found on PATH on $(hostname)"; exit 127; }
[ -d "$repo/.git" ] || [ -f "$repo/.git" ] || { echo "no git repo at $repo on $(hostname)"; exit 66; }
if is_running "$run"; then
  echo "task $id is already running on $(hostname)"; exit 75
fi

cd "$repo"
git fetch -q "$remote" < /dev/null
wt="$(dirname "$repo")/wt/$(basename "$repo")-$id"
if [ -d "$wt" ]; then
  :
elif git show-ref -q --verify "refs/remotes/$remote/task/$id"; then
  git worktree add -q -B "task/$id" "$wt" "$remote/task/$id" < /dev/null
else
  git worktree add -q -b "task/$id" "$wt" "$remote/$main" < /dev/null
fi

mkdir -p "$run"
rm -f "$run/exit" "$run/pid" "$run/result.md" "$run/stderr.log"
printf '%s\n' "$wt" > "$run/wt"
echo "ready $id on $(hostname) in $wt"
