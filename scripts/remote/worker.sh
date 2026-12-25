#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/env.sh"
id="$1"; model="$2"; flags="${3:-}"
run="$HOME/.psmith/$id"

echo $$ > "$run/pid"
wt="$(cat "$run/wt")"
cd "$wt" || { echo 66 > "$run/exit"; exit 66; }
echo "psmith: task $id running in $wt"
# shellcheck disable=SC2086
claude -p --model "$model" $flags < "$run/prompt.md" 2> "$run/stderr.log" | tee "$run/result.md"
code=${PIPESTATUS[0]}
echo "$code" > "$run/exit"
echo
echo "psmith: task $id finished with exit code $code"
exit "$code"
