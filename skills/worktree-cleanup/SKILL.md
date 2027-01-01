---
name: worktree-cleanup
description: Remove worktrees and local branches whose MRs are merged or closed. Use when asked to drop, prune, or clean up merged, closed, stale, or leftover worktrees and branches.
---

# Worktree Cleanup

1. Run `agent-worktree prune --dry-run`, adding the requested `repo/name` arguments for a limited scope. Show the decisions and reasons. Keep everything outside the requested scope.
2. Before removing the current worktree, leave it with `exit_worktree` in pi or `ExitWorktree` with `{"action":"keep"}` in Claude Code. In Codex, stop services this session started with `devenv down && echo agent-ok` in the worktree and run cleanup from the main checkout. Keep the worktree if another session owns its services.
3. Pass every reviewed `remove` row in scope to one `agent-worktree prune repo/name:tip ...` command, using the full commit IDs from the preview. Skip the command when the selection is empty. A bare `prune` covers all worktrees.
4. Ask before removing anything marked `keep`. Use `agent-worktree remove repo/name:tip` for an explicitly selected clean worktree. Only use `remove --force` after exact `go` to discard the named changes and branch.
5. Report what the command removed and the reason for each worktree or branch it kept.
