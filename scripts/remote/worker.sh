#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/env.sh"
id="$1"; model="$2"; flags="${3:-}"
run="$HOME/.psmith/$id"
render="$(dirname "$0")/render.jq"

echo $$ > "$run/pid"
wt="$(cat "$run/wt")"
cd "$wt" || { echo 66 > "$run/exit"; exit 66; }
echo "psmith: task $id running in $wt"
# shellcheck disable=SC2086
claude -p --model "$model" --output-format stream-json --verbose $flags \
  < "$run/prompt.md" 2> "$run/stderr.log" \
  | tee "$run/stream.jsonl" \
  | { jq --unbuffered -rR -f "$render" || cat > /dev/null; }
code=${PIPESTATUS[0]}
jq -r 'select(.type == "result") | .result // empty' "$run/stream.jsonl" > "$run/result.md" 2> /dev/null
echo "$code" > "$run/exit"
echo
echo "psmith: task $id finished with exit code $code"
exit "$code"
