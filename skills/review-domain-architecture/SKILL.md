---
name: review-domain-architecture
description: Review a repository's current domain model, codebase design, and architecture and return ranked evidence-backed findings. Use when asked for a domain or architecture review, the next design findings, the highest-value structural problems, or a fresh re-evaluation after changes.
---

# Review domain and architecture

Return concrete findings from the current repository. Keep findings, proposed corrections, and implementation plans as separate modes.

## Choose the requested mode

- Use **review** by default and report ranked findings only.
- Use **propose** to compare corrections for findings the user selected. Change nothing.
- Use **plan** to divide an approved correction into implementation slices.
- Use **implement** to change code only when explicitly requested.

A request for the “next” or “top” findings stays in review mode. Product opportunities and unfinished roadmap items are not review findings unless the current domain model or architecture makes existing behaviour incorrect.

## Establish the current evidence

1. Read the repository instructions, glossary, relevant ADRs, domain documents, central modules, and their behavioural tests.
2. Inspect the current revision and working tree. Treat earlier reviews as leads, not conclusions.
3. Trace the main domain flows from input through domain decisions to outputs and side effects.
4. Check history when placement, terminology, or duplication may encode an earlier decision.
5. Search before claiming that a concept, rule, test, or interface is missing.

Complete this stage only when the review can name which modules own each central domain decision and which representations cross between them.

## Review through three lenses

### Domain

Look for:

- one term carrying multiple meanings;
- one concept represented by unrelated values that can disagree;
- invalid states accepted by the model;
- missing identity, ownership, lifecycle, direction, unit, or quantity semantics;
- derived or exported data deciding source-domain behaviour;
- code that contradicts the glossary or domain documents.

Use concrete scenarios to prove ambiguity. A missing product feature is not a domain finding.

### Codebase design

Use the vocabulary and principles in the `codebase-design` skill. Look for:

- shallow interfaces that expose implementation coordination;
- raw representations escaping their adapter;
- knowledge duplicated across callers;
- callers and tests crossing different seams for the same behaviour;
- modules whose deletion would merely redistribute their implementation;
- tests that must reconstruct private representations to state behaviour.

File size alone is not evidence. A second adapter or a demonstrated variation must justify a new seam.

### Architecture

Look for:

- dependency direction that contradicts domain ownership;
- decisions split across modules that change for the same reason;
- an adapter making domain decisions;
- orchestration that owns rules instead of sequencing them;
- validation occurring after information needed to validate has been discarded;
- one domain change requiring edits across unrelated locations.

Prefer removing, moving, or deepening an existing module over adding another layer.

## Confirm findings

For every suspected finding:

1. Locate the exact symbols and tests involved.
2. State the valid scenario the current design cannot represent, or the invalid scenario it permits.
3. Check whether another module already enforces the missing rule.
4. Check tests and history for intentional behaviour.
5. Reject the finding when the evidence shows only taste, hypothetical flexibility, file size, or an unfinished feature.

Label an unexecuted failure scenario as an **untested prediction**. Do not present it as confirmed behaviour.

## Rank by consequence

Rank findings in this order:

1. incorrect domain behaviour or corrupted output;
2. ambiguity that permits conflicting domain states;
3. reversed ownership or dependency direction;
4. knowledge spread that makes one change cross unrelated modules;
5. interface or test friction that repeatedly exposes implementation details.

Within a rank, prefer the finding with more callers, more domain importance, or stronger evidence. Recompute the ranking after every repository change; do not preserve a previous top five by inertia.

## Report findings

Open with the review result. For each finding, use:

```markdown
1. Finding title
   - Lens: Domain | Codebase design | Architecture
   - Evidence: `path:line`, `path:symbol`
   - Current behaviour: What the code permits or requires.
   - Consequence: The concrete correctness or maintenance cost.
   - Rank: Why this finding precedes the remaining findings.
```

Keep correction details out of review mode. A short direction such as “ownership belongs with the pattern source” is acceptable only when needed to explain the finding.

Before finishing, confirm that every ranked item has direct repository evidence and that no higher-consequence confirmed finding remains unranked. Make no repository changes during a review request.
