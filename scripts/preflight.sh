#!/usr/bin/env bash
# preflight.sh [host...]
# Checks that each worker's Rex host can be reached and can run a headless claude.
# Exit code 0 only if every host passes.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

hosts="${*:-$HOSTS}"
[ -n "$hosts" ] || die "no hosts: pass them, or set HOSTS in .psmith.env"

failed=0
for host in $hosts; do
  out="$(remote_run "$host" preflight preflight.sh "$REPO_DIR" "$REMOTE" "$MAIN" "$WORKER_MODEL")"
  status=$?
  if [ $status -eq 0 ] && [ "$out" = "ok" ]; then
    printf '%-20s ok\n' "$host"
  else
    case "$out" in FAIL*) ;; *) out="FAIL ${out:-exit $status}" ;; esac
    printf '%-20s %s\n' "$host" "$out"
    failed=1
  fi
done
exit $failed
