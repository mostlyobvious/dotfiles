---
name: worktree-cleanup
description: Remove worktrees and local branches whose MRs are merged or closed. Use when asked to drop, prune, or clean up merged, closed, stale, or leftover worktrees and branches.
---

# Worktree Cleanup

1. Run `agent-worktree prune --dry-run`, adding the requested `repo/name` arguments for a limited scope. Show the decisions and reasons. Keep everything outside the requested scope.
2. Before removing the current worktree, leave it with `exit_worktree` in pi or `ExitWorktree` with `{"action":"keep"}` in Claude Code. In Codex, or when `ExitWorktree` reports no active worktree session, run removal from the main checkout. If the preview keeps the current worktree for `services owned by a session`, run `devenv down && echo agent-ok` in that worktree, then rerun the preview with the same scope from the main checkout. If the guard blocks `devenv down`, another session owns the services: keep the worktree.
3. Pass every reviewed `remove` row in scope to one `agent-worktree prune repo/name:tip ...` command, using the full commit IDs from the preview. Skip the command when the selection is empty. A bare `prune` covers all worktrees.
4. Only report rows kept for `default branch`, `unknown default branch`, `services owned by a session` or `not-a-worktree`: the command keeps them even with `--force`. Ask before removing anything else marked `keep`. Use `agent-worktree remove repo/name:tip` for an explicitly selected clean worktree. Only use `agent-worktree remove --force repo/name:tip` after exact `go` to discard the named changes and branch.
5. Report what the command removed and the reason for each worktree or branch it kept. A `removed` decision confirms worktree removal only; check the `reason` column for `branch kept` or `branch kept after change`.
