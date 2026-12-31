---
name: review-wt
description: Review the local workspace, current changes, selected paths or a whole project, then offer verified fixes. Use for local code review even on the default branch or without a remote.
---

# Review the current workspace

1. Set `scope` from the user's request. An explicit path, project, concern or comparison takes precedence. Otherwise inspect `git status --short --untracked-files=all`:
   - With changes, review staged and unstaged edits, deletions and nonignored untracked files. Record the initial paths and changes so fixes committed during review stay in scope.
   - With a clean tree, review the whole project. Without a first commit, review the existing files.
2. Follow [the shared review rounds](ROUNDS.md) in local mode. Pass `local: true` and the concrete `scope` without `base` or `intent`. Include fixes from the design round in the code round. Review the files as they stand, without fetching or requiring a target branch.
3. Run the full test suite and, if configured, one mutation pass for the modules in scope. Report fixes and their commits, any uncommitted fixes, skipped or blocked findings, and check results. End here without reviewing commits, rewriting history or publishing.
