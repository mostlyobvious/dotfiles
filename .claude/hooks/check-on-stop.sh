#!/usr/bin/env bash
# Claude Code Stop hook (no arguments): run `make check`. On failure, exit 2 so
# Claude Code blocks the stop and hands the failure summary back to the agent to
# fix. A stop that follows such a block (stop_hook_active) gets one more check;
# if that fails too, the turn ends and the user sees a warning instead of
# another retry.
#
# pi onStop command (`check-on-stop.sh <command...>`): run that command with the
# same output. pi-edit-hooks kills it after 60 seconds and drops its output, so
# it stops earlier to report the timeout.
set -uo pipefail

cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0

if [ $# -gt 0 ]; then
  active=false
  limit=55
else
  active=$(jq -r '.stop_hook_active // false')
  limit=0
  set -- make check
fi
name=$(printf '%s' "$*" | tr -cs '[:alnum:]' -)
log=$(git rev-parse --path-format=absolute --git-path "check-on-stop-$name.log")

timeout "$limit" "$@" >"$log" 2>&1
status=$?
[ "$status" -eq 0 ] && exit 0

if [ "$active" = true ]; then
  jq -n --arg log "$log" --arg check "$*" \
    '{systemMessage: "\($check) still fails after one fix attempt; full output in \($log)"}'
  exit 0
fi
{
  printf '%s failed\n' "$*"
  [ "$status" -eq 124 ] && printf 'Timed out after %s seconds\n' "$limit"
  summary=$(sed -n '/❌\|^error:/,$p' "$log")
  printf '%s\n' "${summary:-$(tail -n 40 "$log")}"
  printf 'Full output: %s\n' "$log"
} >&2
exit 2
