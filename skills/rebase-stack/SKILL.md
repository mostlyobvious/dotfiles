---
name: rebase-stack
description: Inspect a chain of dependent MRs, or rebase and push the chain or one MR with the MRs stacked on it. Use when asked to rebase an MR, rebase on main, rebase a chain, stack, or train, restack, or check whether MRs are stacked correctly.
---

# Rebase Stack

A stack is a chain of MRs where each MR targets the branch of the one before it; the first targets the stack's base branch, usually `main`.

## Procedure

1. Resolve the stack: for each MR, read its source and target branch with `glab mr view <iid> -F json`. Follow target branches inward until the target has no MR in the stack; that target is the base branch. Follow source branches outwards from there.
2. Show the chain as `<base> ← A ← B ← C`. Flag any MR whose target does not match the previous MR's source branch. For an inspection, stop here. Continue only when the user requested a rebase or restack. Confirm any target correction with the user before applying it. When the user named one MR, rebase it and every MR stacked on it, and leave the MRs before it unchanged: in the steps below, the named MR is the first MR and its target branch is the base.
3. Fetch `origin` in a stack worktree before changing any branch. Record the fetched commit ID of each source branch and of the stack base. Record each local source tip too. For every source, require `git merge-base --is-ancestor <fetched-source> <local-tip>`; if the check fails, stop and show which branch has remote commits missing locally.
4. Before rebasing any branch, find each MR's fork point with `git merge-base --all <old-target> <local-tip>`. For the first MR use the fetched base as `<old-target>`; for each child use its parent's recorded local tip. Check `git log --oneline <fork-point>..<local-tip>` against the MR's commits. Stop if the fork point is ambiguous or the range would replay commits inherited from the parent.
5. Rebase each MR in order, from its worktree. Check that the local tip still matches the recorded tip. Run `git rebase --onto <new-target> <fork-point>` using the fetched base for the first MR and the parent's new tip for each child.
   - Resolve conflicts; stop and report when a conflict needs a decision.
   - On a `db/schema.rb` conflict limited to the `define(version:)` line, keep the newer version. Regenerating the dump with the local Rails version can rewrite unrelated schema.
   - Push with `git push --force-with-lease=refs/heads/<branch>:<fetched-source> origin <branch>`, using the source ID recorded before the rebase. Stop if the remote moved; a later fetch must not renew the lease.
6. For each MR, check that the description still matches the rebased diff (merge-request skill).
