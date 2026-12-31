---
name: worktree-cleanup
description: Remove worktrees and local branches whose MRs are merged or closed. Use when asked to drop, prune, or clean up merged, closed, stale, or leftover worktrees and branches.
---

# Worktree Cleanup

Worktrees live under `~/Code/worktrees/<repo>/<name>`.

## Procedure

1. Run `worktree-mrs`. It prints one tab-separated row per directory under `~/Code/worktrees`: main checkout, worktree, branch, MR or PR number, state, and the count of uncommitted files. State is opened, merged, closed, none, detached, not-a-worktree, or error.
2. Rerun `worktree-mrs --row <worktree>` for each `error` row; treat a row still in `error` as unknown and keep it.
3. Show a table of what goes and what stays:

   | Repo | Worktree | Branch | MR | State | Dirty |
   | --- | --- | --- | --- | --- | --- |

4. Remove without asking when the MR is merged or closed and the worktree is clean. Ask about dirty worktrees, branches with no MR, and anything the user did not name.
5. When this session runs in a worktree to remove, leave it first: `exit_worktree` in pi, `ExitWorktree` with `{"action":"keep"}` in Claude Code, the main checkout as the command working directory in Codex. Then, for each removal, from the main checkout:
   - keep the worktree and branch while another agent owns its services. Let the last session stop them. Run `devenv down` only for leftover processes with no owner; in Codex, also run `devenv down && echo agent-ok` in the worktree when this session owns its services
   - `git worktree remove <path>`, adding `--force` only for a dirty worktree the user approved
   - `git branch -D <branch>`
6. Run `git worktree prune` in each main checkout touched.
7. Report what was removed and what was kept, with the reason for each kept item.
