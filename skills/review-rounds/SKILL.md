---
name: review-rounds
description: Review local changes, selected paths, a whole project, or a branch, PR or MR in rounds, and offer verified fixes after each. Use for a local code review, or to review or prepare a PR or MR.
---

# Review in rounds

1. Set the scope by [SCOPE.md](SCOPE.md). For a branch, PR or MR, follow [BRANCH.md](BRANCH.md) instead of the steps below. Every other scope, an explicit comparison included, runs in local mode.
2. Record the initial paths and changes so fixes committed during review stay in scope. Follow [the review rounds](ROUNDS.md) in local mode. Pass `local: true` and the concrete `scope` without `base` or `intent`. Include fixes from the design round in the code round. Review the files as they stand, without fetching or requiring a target branch.
3. Run the full test suite and, if configured, one mutation pass for the modules in scope. Report the scope, fixes and their commits, any uncommitted fixes, skipped or blocked findings, and check results. End here without reviewing commits, rewriting history or publishing.
