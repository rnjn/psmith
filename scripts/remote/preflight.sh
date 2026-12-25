#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/env.sh"
repo="$(expand_repo "$1")"; remote="$2"; main="$3"; model="$4"

cd "$repo" 2>/dev/null || { echo "FAIL no repo at $repo"; exit 1; }
git fetch -q "$remote" < /dev/null 2>/dev/null || { echo "FAIL git fetch $remote (check git credentials on the host)"; exit 1; }
git show-ref -q --verify "refs/remotes/$remote/$main" || { echo "FAIL no $remote/$main"; exit 1; }
command -v claude >/dev/null || { echo "FAIL claude not on PATH"; exit 1; }
command -v jq >/dev/null || { echo "FAIL jq not on PATH (needed to show worker output)"; exit 1; }
reply="$(claude -p --model "$model" "Reply with the single word OK" < /dev/null 2>&1)"
case "$reply" in
  *OK*) echo "ok" ;;
  *)    echo "FAIL headless claude: $(printf '%s' "$reply" | head -n 3 | tr '\n' ' ')"; exit 1 ;;
esac
