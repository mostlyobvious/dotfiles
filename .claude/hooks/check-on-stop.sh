#!/usr/bin/env bash
# Stop hook: run the quality gate. On failure, exit 2 so Claude Code blocks the
# stop and hands the failure summary back to the agent to fix. A stop that
# follows such a block (stop_hook_active) gets one more check; if that fails
# too, the turn ends and the user sees a warning instead of another retry.
set -uo pipefail

cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0

active=$(jq -r '.stop_hook_active // false')
log=$(git rev-parse --path-format=absolute --git-path check-on-stop.log)

if ! make check >"$log" 2>&1; then
  if [ "$active" = true ]; then
    jq -n --arg log "$log" \
      '{systemMessage: "make check still fails after one fix attempt; full output in \($log)"}'
    exit 0
  fi
  {
    sed -n '/❌\|^error:/,$p' "$log"
    printf 'Full output: %s\n' "$log"
  } >&2
  exit 2
fi
