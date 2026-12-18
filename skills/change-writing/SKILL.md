---
name: change-writing
description: Write or improve technical prose about code changes. Use for artifacts, commit bodies, MR/PR descriptions, changelogs, release notes, technical docs, API docs, user guides, or reviewer-facing summaries.
compatibility: Requires Vale 3.25 or newer.
---

# Change Writing

## When Invoked

1. Identify the writing job: artifact, commit message, MR/PR description, technical doc, API reference, guide, changelog, release note, or reviewer summary. For an MR/PR description, read the Primary Rules in `../merge-request/SKILL.md` first; they override this skill. For API, SDK, user, or admin docs, read `DOC-CHECKLISTS.md`.
2. Identify the audience: future maintainer, reviewer, operator, API consumer, end user, administrator, or SDK user.
3. Review the source material and preserve applicable templates and conventions: diff, commits, code, tests, existing docs, issue/MR links, changelogs, incidents, user feedback, and project templates.
4. Find gaps: missing context, unclear problem statement, unverified claims, absent examples, undocumented risks, inconsistent terminology, or stale docs.
5. Write the smallest complete artifact that helps the audience decide or act, using concrete evidence and examples.

## Default Shape

- Open with one brief statement of the result, problem, or decision.
- Use compact bullets for distinct facts; use paragraphs only when the reasoning needs a narrative.
- When caller-visible behaviour is not obvious from the diff, use a worked example before the detailed explanation.
- Add detail only when the audience needs it for the next decision or action.

## Writing Standards

- Lead with the problem, not the implementation.
- Explain why the change is needed and what outcome it creates.
- Use progressive disclosure: start with what the reader needs now, then add details.
- Prefer task-based writing for guides: goal, prerequisites, steps, expected result, troubleshooting.
- In MR/PR descriptions, technical docs, and Claude artifacts, when a reader must compare values, calculations, paths, states, or before/after outcomes, replace prose they would have to simulate with a compact example, table, or diagram following `DIAGRAMS.md`: plain text outside artifacts, static or interactive inside one.
- Include only implementation details that affect review, operation, migration, API use, or future changes.
- Record a decision, or the absence of a step, only when it changes what gets built or rules out an option the reader would expect.
- Call out risks, compatibility behavior, rollout constraints, and follow-ups when they matter: name the condition and what breaks under it.
- State how the change was verified when the format calls for verification. Never add a verification section or verification bullet to commit messages.
- For MR/PR descriptions, do not include test counts; they go stale during rebases.
- Link source material when it influenced the change: issue, MR, Slack thread, article, docs, changelog, release, or compare view.
- Trace historical and behavioural claims to a commit, date, or document. When the source cannot be found, say so instead of paraphrasing what it probably said.
- Write for a reader with no prior context. Replace assumptions about prior knowledge with a concrete example.
- For dependency upgrades, link the changelog for the traversed version range. When no changelog exists, link the release or compare view instead.
- Use plain language. Avoid marketing tone, hero language, drama, jargon, filler, and restating the diff.
- For benchmarks, use a table with before/after when there is a baseline, and say how each number was measured.
- Make the subject, title, or first sentence tell the audience whether the change affects them and why it matters: "Stop double-charging retried webhooks", not "Refactor webhook handler".
- Define each domain or internal term before its first use. The text must make sense without following any link.
- Match vocabulary to the audience: a user-facing changelog does not name internal classes or modules.
- In changelogs and release notes, describe what improved ("Imports finish in 2 min"), not what is no longer broken. Cut entries like `various improvements and bugfixes`.
- Use passive voice deliberately in incident write-ups and reverts to keep the focus off who caused the failure.
- Write sentences specific to this change. A sentence that could move unchanged into another project's text says nothing; cut it.
- When a number, name, or mechanism is missing from the sources, say so ("We have not benchmarked query time before and after") instead of estimating one.
- Docs and code comments describe current behavior. The previous approach belongs in the commit, changelog, or migration guide.
- In a plan or proposal, give each statement one state: current, decided, proposed, or possible. Name the source of a decided one (issue, owner, or approved document); with no source, write it as proposed or cut it.
- Write only text addressed to the reader. Instructions about the text ("keep it short") and chat wrappers (`Let me know if you'd like me to`, `I've gone ahead and`) stay in the conversation.
- Put each sentence's subject and verb within its first few words, and rewrite noun stacks such as `retry handling configuration` as a verb phrase.

## Improving Existing Text

When asked to improve a draft someone else wrote:

- Make the smallest edit that fixes the problem, and keep the author's vocabulary and tone.
- Keep quotes, error strings, commands, and the user's own words exactly as written.
- Return "This needs no changes" when the draft already meets the standards.

## Review Pass

Run this on the finished draft before presenting it, and revise every hit:

1. Resolve `scripts/lint` from this skill's directory and run it on the finished artifact. Pass Markdown file paths as arguments; pipe extensionless files or chat-only text through standard input. Fix every alert in authored prose, preserve required quoted text exactly, then rerun Vale until no authored-prose alerts remain.
2. Search the whole text, headings, titles, and list items included, for groups of three and one-line closers.
3. Re-read the finished text against Default Shape and Writing Standards. Confirm every claim against the source, preserve project terms, and include only what the reader needs for the next action. For a comparison-heavy behaviour change, continue only when a reader can name one concrete input, its result before, its result after, and the cause without mentally executing the prose.
