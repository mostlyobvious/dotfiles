# Saves the session data Claude Code passes on stdin for the statusline
# plugin, which draws it on the permission mode row. Prints nothing; Claude
# Code still keeps an empty row for the status line.

input=$(cat)
session_id=$(echo "$input" | jq -r '.session_id')

dir="${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline"
mkdir -p "$dir"
tmp=$(mktemp "$dir/.XXXXXX")
printf '%s' "$input" > "$tmp"
mv "$tmp" "$dir/$session_id.json"
