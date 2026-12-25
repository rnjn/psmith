#!/usr/bin/env bash
# merge-gate.sh <task-id> [test command]
# Rebases task/<task-id> on main in an integration worktree, runs the tests and,
# if they pass, fast-forwards main on the remote. Run one at a time.
#
# First line of output / exit code:
#   MERGED 0 | CONFLICT 2 | TESTS_FAILED 3 | PUSH_REJECTED 4 | NO_BRANCH 5 | EMPTY 6
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ $# -ge 1 ] || die "usage: merge-gate.sh <task-id> [test command]"
id="$1"; shift
valid_id "$id"
test_cmd="${*:-$TEST_CMD}"
[ -n "$test_cmd" ] || die "no test command: pass one, or set TEST_CMD in .psmith.env"

mkdir -p "$STATE_DIR/results"
log="$STATE_DIR/results/$id.test.log"

cd "$REPO_ROOT" || die "cannot enter $REPO_ROOT"
git fetch -q --prune "$REMOTE" || die "git fetch failed"

if ! git show-ref -q --verify "refs/remotes/$REMOTE/task/$id"; then
  echo "NO_BRANCH: $REMOTE/task/$id does not exist"; exit 5
fi

# A separate worktree, so the user's checkout is never touched.
int="$(dirname "$REPO_ROOT")/wt/$(basename "$REPO_ROOT")-integration"
if [ ! -d "$int" ]; then
  git worktree add -q --detach "$int" "$REMOTE/$MAIN" || die "could not create $int"
fi
cd "$int" || die "cannot enter $int"
git rebase --abort > /dev/null 2>&1
git reset -q --hard
git clean -fdq
git checkout -q --detach "$REMOTE/task/$id" || die "could not check out $REMOTE/task/$id"

if [ "$(git rev-list --count "$REMOTE/$MAIN..HEAD")" -eq 0 ]; then
  echo "EMPTY: task/$id has no commits beyond $MAIN"; exit 6
fi

if ! git rebase -q "$REMOTE/$MAIN" > "$log" 2>&1; then
  files="$(git diff --name-only --diff-filter=U | tr '\n' ' ')"
  git rebase --abort > /dev/null 2>&1
  echo "CONFLICT: task/$id does not rebase cleanly on $MAIN"
  echo "conflicting files: $files"
  exit 2
fi

if ! ( eval "$test_cmd" ) > "$log" 2>&1; then
  echo "TESTS_FAILED: '$test_cmd' failed on task/$id rebased on $MAIN"
  echo "full log: $log"
  echo "--- last 60 lines ---"
  tail -n 60 "$log"
  exit 3
fi

# A plain push is fast-forward only, so this fails safely if main has moved.
if ! git push -q "$REMOTE" "HEAD:refs/heads/$MAIN" 2>> "$log"; then
  echo "PUSH_REJECTED: $MAIN moved during the gate. Run merge-gate.sh again."
  exit 4
fi

sha="$(git rev-parse --short HEAD)"
git push -q "$REMOTE" --delete "task/$id" > /dev/null 2>&1
echo "MERGED: task/$id is on $MAIN at $sha"
exit 0
