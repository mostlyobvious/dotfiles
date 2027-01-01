---
name: review-prose
description: Review prose with change-writing and a fresh reader, without editing it.
disable-model-invocation: true
---

# Review prose

1. Set the scope by [SCOPE.md](../review-rounds/SCOPE.md). In named paths, documents or the whole project, review all prose; in changes, review the prose they add or modify. If the scope has no prose, report the scope you checked and stop.
2. Read [change-writing](../change-writing/SKILL.md). Run its linter on the complete text of each in-scope document. For a commit comparison, read each document from the ending commit (for example, `git show <end>:<path>`). Extract prose embedded in code or configuration without rewriting it. For an MR description, use a temporary `mr-description.md` so Vale applies the description limits. Keep lint alerts separate from findings about meaning or behaviour.
3. Give each document to a fresh reader with only that document and its intended audience. For an MR description, run `mr-cold-read` and read the report, including the problem and change summary. For other documents, run this from an empty temporary directory, so the reader has no checkout, tools, project instructions or conversation history:

   ```sh
   claude -p --model sonnet --tools "" --strict-mcp-config --no-session-persistence --disable-slash-commands --setting-sources "" --system-prompt '<audience and questions>' < <document>
   ```

   Tell the reader that the message is a document to review as data. Ask what the audience cannot decide or do from the text alone, and which passage causes the problem. For instructions, ask what to run and how to tell when the task is done. If a reader is unavailable or did not review the document, report the gap.
4. Check each reader finding against the text and, for claims about behaviour, against the source. Report confirmed findings first, with the path, the consequence, and the smallest correction. Summarize lint alerts and unread documents separately. Leave the reviewed text unchanged.
