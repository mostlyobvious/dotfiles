# Runs under writeShellApplication (set -euo pipefail).
root=${1:-$HOME/Code/worktrees}

row() {
  local worktree=$1 common main branch dirty origin host project number state found filter
  if [ ! -e "$worktree/.git" ]; then
    printf -- '-\t%s\t-\t-\tnot-a-worktree\t-\n' "$worktree"
    return
  fi
  common=$(git -C "$worktree" rev-parse --path-format=absolute --git-common-dir)
  main=${common%/.git}
  branch=$(git -C "$worktree" branch --show-current)
  dirty=$(git -C "$worktree" status --porcelain | wc -l | tr -d ' ')
  origin=$(git -C "$main" remote get-url origin 2>/dev/null || true)
  host=$(sed -E 's#^(ssh://)?(git@|https://)([^:/]+)[:/].*#\3#' <<<"$origin")
  project=$(sed -E 's#^(ssh://)?(git@|https://)[^:/]+[:/]##; s#\.git$##' <<<"$origin")
  number=-
  state=none

  if [ -z "$branch" ]; then
    state=detached
  elif [ "$host" = gitlab.com ] || [ "$host" = github.com ]; then
    for filter in open all; do
      if [ "$host" = gitlab.com ]; then
        if ! found=$(glab api "projects/$(jq -rn --arg p "$project" '$p | @uri')/merge_requests?source_branch=$(jq -rn --arg b "$branch" '$b | @uri')&state=${filter/open/opened}&per_page=1" 2>/dev/null); then
          state=error
          break
        fi
      elif ! found=$(gh pr list -R "$project" --head "$branch" --state "$filter" --limit 1 --json number,state 2>/dev/null); then
        state=error
        break
      fi
      read -r number state < <(jq -r 'first // {} | "\(.iid // .number // "-") \((.state // "none") | ascii_downcase | sub("^open$"; "opened"))"' <<<"$found")
      [ "$state" = none ] || break
    done
  else
    state=unknown-host
  fi

  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$main" "$worktree" "${branch:--}" "$number" "$state" "$dirty"
}

if [ "${1-}" = --row ]; then
  row "$2"
  exit
fi

printf 'main\tworktree\tbranch\tmr\tstate\tdirty\n'
find "$root" -mindepth 2 -maxdepth 2 -type d -print0 |
  xargs -r -0 -P 8 -n 1 "$0" --row |
  sort
