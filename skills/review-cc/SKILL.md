---
name: review-cc
description: Review a branch's code for correctness and consistency. Use when asked to review code "C C", for correctness, for consistency, or whether the code does what it claims.
context: fork
---

# Review: Correctness, Consistency

Review the code the branch changes against its target. Read the diff and, for claims, the MR description and commits. Leave the wording of messages and the commit structure to review-wc.

## Correctness

- The code does what the MR description claims; check each claim against the diff.
- Edge cases the change touches have tests; tests pin behaviour, not plumbing.
- Run the mutant skill on changed Ruby code when the project uses mutant.

## Consistency

- Naming, layout, and idiom match the surrounding code.

## Report

List findings by severity with `file:line`. Apply fixes only when asked.
