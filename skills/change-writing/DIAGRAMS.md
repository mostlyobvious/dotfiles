# Plain-text diagrams

In MR/PR descriptions and technical docs, use a fenced plain-text diagram when a reviewer must compare execution paths, data flows, state transitions, or before/after outcomes.

Use this shape for divergent behaviour:

```text
                         <shared input>
                               │
                ┌──────────────┴──────────────┐
                ▼                             ▼
             <path A>                      <path B>
             <choice>                      <choice>
                │                             │
                ▼                             ▼
          <outcome A>                   <outcome B>
                └──────────────┬──────────────┘
                               ▼
                       <observed problem>
```

- Replace every placeholder with verified domain values and terms.
- Label behaviour and outcomes rather than only class or method names.
- Keep arrows directional, each diagram focused on one question, and every line within 90 columns.
- Check alignment in a monospace rendering.
- Let the prose after the diagram explain the fix or decision instead of repeating every label.
- Prefer plain text when the artifact must remain readable in a terminal, commit message, or copied review; otherwise choose the format that communicates the relationship most clearly.
