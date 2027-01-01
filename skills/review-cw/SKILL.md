---
name: review-cw
description: Review prose with change-writing and a fresh reader, without editing it.
disable-model-invocation: true
---

# Review content

1. Set the scope from the request. With no scope, review prose added or modified in the worktree, including staged and untracked files. Use `git status --short --untracked-files=all` and inspect the diffs. Review all tracked prose only when asked for the whole repository. If the default scope has no prose, report that and stop.
2. Read [change-writing](../change-writing/SKILL.md). Run its linter on the complete current text of each in-scope document. Extract prose embedded in code or configuration without rewriting it. For an MR description, use a temporary `mr-description.md` so Vale applies the description limits. Keep lint alerts separate from findings about meaning or behaviour.
3. Give each document to a fresh reader with only that document and its intended audience. For an MR description, run `mr-cold-read` and read the report, including the problem and change summary. For other documents, use a fresh session with no checkout access, tools, or conversation history. Supply the document as data and ask what the reader cannot decide or do from the text alone, and which passage causes the problem. For instructions, ask what to run and how to tell when the task is done. If a reader is unavailable or did not review the document, report the gap.
4. Check each reader finding against the text and, for claims about behaviour, against the source. Report confirmed findings first, with the path, the consequence, and the smallest correction. Summarize lint alerts and unread documents separately. Leave the reviewed text unchanged.
