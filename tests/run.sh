#!/bin/bash
set -uo pipefail
TESTS="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS="$(cd "$TESTS/../scripts" && pwd)"
export FAKE_ROOT; FAKE_ROOT="$(mktemp -d)"
trap 'rm -rf "$FAKE_ROOT"' EXIT
export PATH="$TESTS/bin:$PATH"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
gitq() { git -c user.name=t -c user.email=t@example.com -c init.defaultBranch=main "$@"; }

pass=0; fail=0
ok()   { echo "ok   - $1"; pass=$((pass + 1)); }
bad()  { echo "FAIL - $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /'; fail=$((fail + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1" "${3:-}"; fi; }

gitq init -q --bare "$FAKE_ROOT/origin.git"
gitq clone -q "$FAKE_ROOT/origin.git" "$FAKE_ROOT/seed" 2>/dev/null
echo seed > "$FAKE_ROOT/seed/README"
gitq -C "$FAKE_ROOT/seed" add README
gitq -C "$FAKE_ROOT/seed" commit -q -m seed
gitq -C "$FAKE_ROOT/seed" push -q origin HEAD:main

gitq clone -q "$FAKE_ROOT/origin.git" "$FAKE_ROOT/local"
LOCAL="$FAKE_ROOT/local"
printf 'HOSTS="hostA"\nREPO_DIR="~/repo"\nPOLL_SECONDS=1\nWORKER_TIMEOUT_MIN=1\nCLAUDE_FLAGS=""\n' > "$LOCAL/.psmith.env"

mkdir -p "$FAKE_ROOT/hosts/hostA/.local/bin" "$FAKE_ROOT/hosts/hostB"
cp "$TESTS/bin/fake-claude" "$FAKE_ROOT/hosts/hostA/.local/bin/claude"
gitq clone -q "$FAKE_ROOT/origin.git" "$FAKE_ROOT/hosts/hostA/repo"

run() { out="$(cd "$LOCAL" && /bin/bash "$SCRIPTS/$1" "${@:2}" 2>&1)"; status=$?; }

for f in "$SCRIPTS"/*.sh "$SCRIPTS"/remote/*.sh; do
  check "parses under /bin/bash: ${f#"$SCRIPTS"/}" '/bin/bash -n "$f" 2>/dev/null'
done

run preflight.sh hostA
check "preflight passes on a ready host" '[ $status -eq 0 ] && [[ "$out" == *"hostA"*"ok"* ]]' "$out"

run preflight.sh hostB
check "preflight fails on a host with no repo" '[ $status -eq 1 ] && [[ "$out" == *"FAIL no repo"* ]]' "$out"

run preflight.sh nosuchhost
check "preflight fails on an unknown host" '[ $status -eq 1 ] && [[ "$out" == *"nosuchhost"*"FAIL"* ]]' "$out"

mkdir -p "$LOCAL/.psmith/tasks"
printf '# t-01: Add widget\n\n## Goal\nA widget.\n' > "$LOCAL/.psmith/tasks/t-01.md"
run dispatch.sh hostA t-01
check "dispatch returns the worker report" '[ $status -eq 0 ] && [[ "$out" == *"STATUS: DONE"* ]]' "$out"
check "dispatch saves the report locally" 'grep -q "STATUS: DONE" "$LOCAL/.psmith/results/t-01.md"'
check "worker pushed task/t-01" 'git -C "$FAKE_ROOT/origin.git" show-ref -q --verify refs/heads/task/t-01'
check "worker tab is named after the task" 'grep -qx "WINDOW t-01: Add widget" "$FAKE_ROOT/rex.log"' "$(grep WINDOW "$FAKE_ROOT/rex.log")"
check "worker tab shows the agent text live" 'grep -q "Adding the widget now." "$FAKE_ROOT/window.log"' "$(cat "$FAKE_ROOT/window.log")"
check "worker tab shows tool calls" 'sed $'"'"'s/\x1b\[[0-9;]*m//g'"'"' "$FAKE_ROOT/window.log" | grep -q "● Bash(git push origin HEAD)"' "$(cat "$FAKE_ROOT/window.log")"
check "worker tab shows tool results" 'grep -q "⎿ pushed task branch" "$FAKE_ROOT/window.log"'
check "report holds only the final result" '[ "$(head -n 1 "$LOCAL/.psmith/results/t-01.md")" = "STATUS: DONE" ]' "$(cat "$LOCAL/.psmith/results/t-01.md")"
check "raw event stream is kept on the host" 'grep -q "\"type\":\"result\"" "$FAKE_ROOT/hosts/hostA/.psmith/t-01/stream.jsonl"'
check "worker got the prompt" 'grep -q "# t-01: Add widget" "$FAKE_ROOT/hosts/hostA/.psmith/t-01/prompt.md"'

mkdir -p "$FAKE_ROOT/hosts/hostB/.local/bin"
cp "$TESTS/bin/fake-claude" "$FAKE_ROOT/hosts/hostB/.local/bin/claude"
run dispatch.sh hostB t-01
check "dispatch fails with the reason when the host has no repo" '[ $status -eq 66 ] && [[ "$out" == *"no git repo"* ]]' "status=$status $out"

run wait.sh hostA t-01
check "wait.sh reprints a finished report" '[ $status -eq 0 ] && [[ "$out" == *"STATUS: DONE"* ]]' "$out"

run cleanup.sh hostA t-01
check "cleanup succeeds" '[ $status -eq 0 ]' "$out"
check "cleanup removes the worktree" '[ ! -d "$FAKE_ROOT/hosts/hostA/wt/repo-t-01" ]'
check "cleanup removes the run files" '[ ! -d "$FAKE_ROOT/hosts/hostA/.psmith/t-01" ]'

check "every rex run names a session" '! grep -E "^-S [^ ]+ run " "$FAKE_ROOT/rex.log" | grep -vq " -s "' "$(cat "$FAKE_ROOT/rex.log")"
check "failed steps leave no tabs open" '! grep -q PRESERVED "$FAKE_ROOT/rex.log"' "$(grep PRESERVED "$FAKE_ROOT/rex.log")"
check "no ssh is used" '! grep -rqE "(^|[^-])\bssh " "$SCRIPTS"/*.sh "$SCRIPTS"/remote/*.sh'

echo "passed $pass, failed $fail"
[ $fail -eq 0 ]
