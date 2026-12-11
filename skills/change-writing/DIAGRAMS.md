# Plain-text diagrams

In MR/PR descriptions and technical docs, choose the compact representation that lets a reviewer understand the comparison in one pass:

- Use a worked code or data example when one input and its output explain the change.
- Use a table when the same measures apply to each alternative.
- Use a fenced plain-text diagram for execution paths, data flows, state transitions, or multi-step before/after outcomes.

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
