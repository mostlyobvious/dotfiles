---
name: review-commits
description: Review a branch's why and cohesion, meaning its MR description and whether its commits make logical units. Use when asked to review "W C", the MR description, commit structure, or whether commits make logical units.
context: fork
effort: high
---

# Review: Why, Cohesion

Review the branch as a change: the MR description and each commit against the final diff. Leave the code itself to review-correctness.

Use the caller's base, or set the scope by [SCOPE.md](../review-rounds/SCOPE.md). Skip its local changes case, and name any local changes the review left out.

## Why

Check this before cohesion, and report its findings first.

- Read the MR description alone and state the problem it solves in one sentence; when you cannot, report that as the top finding.
- The description follows the Primary Rules in `../merge-request/SKILL.md`.
- The MR description and commit messages match the current diff and leave out work this MR does not do.

## Cohesion

- Each commit is one logical change that builds and passes on its own.
- Commits are ordered so each one reads as a step from the previous; decisions reversed later in the branch are squashed away.
- The MR serves one goal, with each concern in its own commits; apply the split test from `../merge-request/SKILL.md`.

## Report

Unless the caller checks findings separately, confirm each one against the description, commits or diff it cites, and drop the rest. List findings by severity. Propose the new commit series as a list of subjects, naming for each the current commits it takes in and any message to reword. Apply changes only when asked.
