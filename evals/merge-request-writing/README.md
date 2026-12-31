# Merge-request writing evaluation

These cases check whether the merge-request skill chooses an explanation shape before drafting. Every case is synthetic so the public repository carries no private source material.

Run one generation and judge it:

```fish
evals/bin/writing-trial evals/merge-request-writing/cases/status-shares claude-opus-5-5 /tmp/status-shares.json
evals/bin/writing-judge evals/merge-request-writing/cases/status-shares /tmp/status-shares.json claude-opus-5-5 /tmp/status-shares-judge.json
```

Use an unprefixed model for Claude, `pi:<provider>/<model>` for Pi or
`codex:<model>` for Codex. Pi and Codex receive the case text directly
in a fresh directory with shell tools disabled. The same Claude judge
reads each harness's result.

Run each case several times when comparing skill revisions. Model output varies, so one pass checks wiring rather than reliability.

The `cold-read` directory contains a prose comparison, the same comparison as a table, and a simple change. Use them to check that `mr-cold-read` requests a compact shape only for the prose comparison and reconstructs the table without missing replay fields.

The cases cover:

- a calculation that needs a worked example, table, or diagram;
- a process change that needs a diagram;
- a code transformation best shown as code;
- a simple dependency removal that should not gain a visual.

Real merge requests may inform new failure modes, but their text, names, links, code, and data stay outside this repository. Add only synthetic cases here.
