# Plain-text diagrams

When a reader must compare behaviour, values, paths, or states, choose the compact representation that makes the difference clear in one pass:

- Use a worked code or data example when one input and its output explain the change.
- Use a table when the same measures apply to each alternative.
- Use a fenced plain-text diagram for execution paths, data flows, state transitions, or multi-step before/after outcomes.

Let `mermaid-ascii` lay out every diagram: write the Mermaid source to a scratch file, render it, and paste the output into a `text` fenced block.

```sh
mermaid-ascii -p 0 -y 2 --max-width 90 -f diagram.mmd
```

It reads two diagram types: `graph` (or `flowchart`) with a direction such as `TD` or `LR`, and `sequenceDiagram`. Draw state transitions as a `graph`. When it warns that the graph exceeds `--max-width`, switch `LR` to `TD` or shorten labels.

Use this shape for divergent behaviour:

```mermaid
graph TD
  input[<shared input>] --> a[<path A>: <choice>]
  input --> b[<path B>: <choice>]
  a --> oa[<outcome A>]
  b --> ob[<outcome B>]
```

Put before and after side by side in one `subgraph before … end` and one `subgraph after … end`.

- Replace every placeholder with verified domain values and terms.
- Label behaviour and outcomes rather than only class or method names.
- Keep each diagram focused on one question.
- Let the prose after the diagram explain the fix or decision instead of repeating every label.
- Prefer plain text when the artifact must remain readable in a terminal, commit message, or copied review; otherwise choose the format that communicates the relationship most clearly.
