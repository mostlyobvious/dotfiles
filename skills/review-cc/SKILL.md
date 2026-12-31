---
name: review-cc
description: Review code for correctness and consistency. Use when asked to review code "C C", for correctness, for consistency, or whether the code does what it claims.
context: fork
effort: high
---

# Review: Correctness, Consistency

Use the caller's scope. For a local review, inspect the current files directly. For a branch review, read the diff against the target, the commits and any request description. Leave the wording of messages and the commit structure to review-wc.

## Correctness

- Check the behaviour against the stated requirements and any claims in the request description.
- Edge cases in scope have tests; tests pin behaviour, not plumbing.
- Unless the caller schedules mutation tests separately, use `mutant` for Ruby and `mutmut` for Python where the project uses them.
- State each bug as a failure scenario: the concrete input or state, and the wrong output, error, or crash it produces. A bug you cannot reduce to one is not a finding.

## Consistency

- Naming, layout, and idiom match the surrounding code.

## Rules

- Read the instruction files in force for the repository: `~/.claude/CLAUDE.md`, then the repository's `CLAUDE.md` and `AGENTS.md`, honouring exclusions they state.
- Check the code in scope against applicable rules: comments, config defaults, dead code, dependency scope, files outside the change's purpose, and the repository's own conventions. Leave test style to test-design and commit structure to review-wc.
- Quote the rule word for word in each rule finding.

## Report

List findings by severity with `file:line`, and classify them only for a branch review:

- `introduced`: the branch adds the problem or makes it worse.
- `pre_existing`: the problem was there before the branch. List these after the others, as candidates for a separate MR.

Apply fixes only when asked.
