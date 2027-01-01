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

Put before and after side by side in one `subgraph before … end` and one `subgraph after … end`. Give their nodes different IDs, such as `old_input` and `new_input`: a shared ID draws one node, in the first subgraph only.

- Replace every placeholder with verified domain values and terms.
- Label behaviour and outcomes rather than only class or method names.
- Keep each diagram focused on one question.
- Let the prose after the diagram explain the fix or decision instead of repeating every label.
- Prefer plain text when the artifact must remain readable in a terminal, commit message, or copied review; otherwise choose the format that communicates the relationship most clearly.

# Interactive diagrams in Claude artifacts

Draw it static when the whole flow fits in one view or the reader must compare cases side by side. Make it interactive when the detail exceeds one view, when readers want different slices, or when the flow is best read step by step.

- Write the flow as data: one record per step with sender, receiver, short label, heading, example data, the change that introduces it, and a note.
- Build scenarios from shared step lists, so a common prefix is written once.
- Draw the diagram from that data. Selecting a step shows its example data; selecting a change dims the steps the change leaves alone.
- Fill example data with verified requests, queries, and events, never placeholders.
- Add a control only for a question the reader asks: which case, what data, which change.
- Keep the page readable with nothing selected: open on the main scenario's first step and summarise each scenario in a sentence.
