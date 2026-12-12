# Runs under writeShellApplication (set -euo pipefail), hence the
# `|| true` guards on assignments from commands allowed to fail.

input=$(cat)

cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd')
model=$(echo "$input" | jq -r '.model.display_name')
effort=$(echo "$input" | jq -r '.effort.level // empty')
worktree=$(echo "$input" | jq -r '.workspace.git_worktree // .worktree.name // empty')
lines_added=$(echo "$input" | jq -r '.cost.total_lines_added // 0')
lines_removed=$(echo "$input" | jq -r '.cost.total_lines_removed // 0')

# Context %: always present. 5h quota: Pro/Max only, after first API response.
ctx_used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
rl5_used=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
rl5_resets=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
cold_tokens=$(echo "$input" | jq -r 'select(.prompt_cache.warm == false) | .prompt_cache.recache_tokens_if_cold // empty')
now=$(date +%s)

DIM="\033[2m"
RESET="\033[0m"
GREEN="\033[32m"
YELLOW="\033[33m"
RED="\033[31m"

usage_color() {
  if   [ "$1" -ge 80 ]; then printf '%s' "$RED"
  elif [ "$1" -ge 50 ]; then printf '%s' "$YELLOW"
  else                       printf '%s' "$GREEN"; fi
}

sep="${DIM} · ${RESET}"

out="${DIM}${model,,}${RESET}"
if [ -n "$effort" ]; then
  out="${out}${sep}${DIM}${effort,,}${RESET}"
fi

if [ -n "$ctx_used" ]; then
  ctx_pct=$(printf '%.0f' "$ctx_used")
  out="${out}${sep}${DIM}ctx${RESET} $(usage_color "$ctx_pct")${ctx_pct}%${RESET}"
fi

if git -C "$cwd" --no-optional-locks rev-parse --show-toplevel >/dev/null 2>&1; then
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
    || git -C "$cwd" --no-optional-locks describe --tags --exact-match HEAD 2>/dev/null \
    || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null | sed 's/^/@/') || true

  dirty=""
  if ! git -C "$cwd" --no-optional-locks diff-index --quiet HEAD 2>/dev/null \
    || [ -n "$(git -C "$cwd" --no-optional-locks ls-files --others --exclude-standard)" ]; then
    dirty=" •"
  fi

  upstream=""
  counts=$(git -C "$cwd" --no-optional-locks rev-list --count --left-right '@{upstream}...@' 2>/dev/null) || true
  if [ -n "$counts" ]; then
    behind=$(echo "$counts" | cut -f1)
    ahead=$(echo "$counts" | cut -f2)
    if [ "$ahead" != "0" ] && [ "$behind" != "0" ]; then
      upstream=" ↑${ahead} ↓${behind}"
    elif [ "$ahead" != "0" ]; then
      upstream=" ↑${ahead}"
    elif [ "$behind" != "0" ]; then
      upstream=" ↓${behind}"
    fi
  fi

  location="$worktree"
  if [ -z "$location" ]; then
    case "$cwd" in
      "$HOME") location="~" ;;
      "$HOME"/*) location="~${cwd#"$HOME"}" ;;
      *) location="$cwd" ;;
    esac
  fi
  out="${out}${sep}${branch}"
  if [ "$location" != "$branch" ]; then
    out="${out} ${DIM}${location}${RESET}"
  fi
  out="${out}${dirty}${upstream}"
fi

out="${out}${sep}${GREEN}+${lines_added}${RESET} ${RED}-${lines_removed}${RESET}"

if [ -n "$rl5_used" ]; then
  rl5_pct=$(printf '%.0f' "$rl5_used")
  out="${out}${sep}${DIM}5h${RESET} $(usage_color "$rl5_pct")${rl5_pct}%${RESET}"
  if [ -n "$rl5_resets" ] && [ "$rl5_resets" -gt "$now" ] 2>/dev/null; then
    mins=$(( (rl5_resets - now) / 60 ))
    if [ "$mins" -ge 60 ]; then reset_fmt="$(( mins / 60 ))h$(( mins % 60 ))m"; else reset_fmt="${mins}m"; fi
    out="${out} ${DIM}${reset_fmt}${RESET}"
  fi
fi

if [ -n "$cold_tokens" ] && [ "$cold_tokens" -ge 100000 ]; then
  out="${out}${sep}${YELLOW}cold $(( cold_tokens / 1000 ))k${RESET}"
fi

printf "%b" "$out"
