---
name: review-cc
description: Review a branch's code for correctness and consistency. Use when asked to review code "C C", for correctness, for consistency, or whether the code does what it claims.
context: fork
effort: high
---

# Review: Correctness, Consistency

Review the code the branch changes against its target. Read the diff and, for claims, the MR description and commits. Leave the wording of messages and the commit structure to review-wc.

## Correctness

- The code does what the MR description claims; check each claim against the diff.
- Edge cases the change touches have tests; tests pin behaviour, not plumbing.
- Run the mutant skill on changed Ruby code when the project uses mutant.
- Run the mutmut skill on changed Python code when the project uses mutmut.
- State each bug as a failure scenario: the concrete input or state, and the wrong output, error, or crash it produces. A bug you cannot reduce to one is not a finding.

## Consistency

- Naming, layout, and idiom match the surrounding code.

## Rules

- Read the instruction files in force for the repository: `~/.claude/CLAUDE.md`, then the repository's `CLAUDE.md` and `AGENTS.md`, honouring exclusions they state.
- Check the diff against each rule a diff can break: comments, config defaults, dead code, dependency scope, files outside the change's purpose, and the repository's own conventions. Leave test style to review-wewut and commit structure to review-wc.
- Quote the rule word for word in each rule finding.

## Report

List findings by severity with `file:line`, and mark each one:

- `introduced`: the branch adds the problem or makes it worse.
- `pre-existing`: the problem was there before the branch. List these after the others, as candidates for a separate MR.

Apply fixes only when asked.
