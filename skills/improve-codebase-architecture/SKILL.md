---
name: improve-codebase-architecture
description: Find where changes to the domain model or architecture would pay off most, then explore one design together. Request HTML for a visual report.
disable-model-invocation: true
---

# Improve Codebase Architecture

## 1. Find opportunities

Start with the area or pain point the user named. Otherwise use `git log --stat` to find areas that repeatedly change together. Widen the search if no area stands out.

Follow [Architecture and domain review](../codebase-design/SKILL.md#architecture-and-domain-review) in that scope. When subagents are available, give a fresh explorer the scope and the same review instructions. Otherwise, including in Pi without subagents, trace the examples yourself. Verify each candidate against the code before ranking it.

## 2. Recommend where to start

Default to a short comparison in chat. For each candidate, name the affected files, show the example that exposes the problem, and compare the current behaviour or cost with the proposed change. Explain which tests would become easier or more reliable. If a candidate reopens a recorded decision, cite the decision and the evidence for revisiting it.

Only when the user requests HTML, use [HTML-REPORT.md](HTML-REPORT.md). Give each candidate a before/after diagram and a recommendation strength. Write to `<tempdir>/architecture-review-<timestamp>.html`, open it with the platform's default viewer and report its absolute path.

If no candidate warrants a change, explain why and stop. Otherwise recommend one candidate and explain why it comes first. Save interface proposals for the selected candidate. Ask: “Which of these would you like to explore?”

## 3. Explore the selected design

Use `grilling` and `domain-modeling` to settle the rule, who owns it and how callers exercise it. Check facts yourself when delegation is unavailable. Decide which tests still protect the intended behaviour.

- To compare interfaces, follow [Design It Twice](../codebase-design/DESIGN-IT-TWICE.md). Without subagents, work through the contrasting constraints sequentially in this session.
- If the user rejects the candidate, apply the ADR criteria in `domain-modeling` before offering to record why.
