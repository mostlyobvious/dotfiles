---
name: commit
description: Create a git commit following project conventions. Use this skill when asked to commit changes, group changes into commits, or prepare commits.
---

# Commit

The change-writing skill loads with this one; apply it before drafting the message.

## Format

```
<Capitalized imperative subject ≤50 chars>

<Body wrapped at 72 cols, explaining why.>
```

- Subject: Capitalized imperative ("Fix bug", not "Fixed"). No trailing period.
- Blank line between subject and body. Body wrapped at 72 cols, except for an unsplittable URL on its own line.
- Prefer `*` bullet points in the body over prose paragraphs. Hanging indent for wrapped lines. Blank lines between points.
- Body explains **why** (and, when non-obvious, **how** and **what effects** — benchmarks, side effects, risks, follow-ups). Skip questions that don't apply. Never restate the diff.
- Write for the next maintainer: record the problem or decision, the expected outcome, and any operational or compatibility impact.
- Link the source when it has a URL: the reference article or blog post that informed the change, the guide or documentation it follows, the dependency changelog/release/compare view, or the decision behind it (task, issue, message).
- Do not reference related commits by hash; rebases replace hashes. Link a durable issue, merge request, or document instead.
- Context you would otherwise give a reviewer in chat or a review comment belongs in the body.
- Exclude review chatter and links that expire, such as preview or test-environment URLs.

## Procedure

1. Use `git status`, `git diff --staged`, and `git diff` when needed to confirm that the staged files form one logical change; split unrelated concerns.
2. Draft the subject and body. Count the subject's characters and shorten it until it has at most 50.
3. Write the exact message to a temporary file with Write.
4. Commit with `git commit -F <message-file>` and no `--no-verify`; do not amend a published commit.
5. Verify that `git show -s --format=%B HEAD` matches the draft; the commit hook may have rewrapped body lines over 72 characters.
6. For a rewritten commit series, verify the final order and subjects against the agreed series, and confirm every change belongs to exactly one commit.
7. Report the commit hash and subject.
