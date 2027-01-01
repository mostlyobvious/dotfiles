# Design and code review rounds

A leading `low`, `medium`, `high`, `xhigh` or `max` in the arguments sets the agents' reasoning effort: pass it as `effort` in both workflows' `args`. Without one, leave `effort` out.

Run the following round first with `reviews: ["design"]`, then with `reviews: ["correctness", "tests"]` on the result. Finish the chosen fixes before starting the next round. Stop ends the entire review, including any publication steps.

## Find

Run `review-find` with `args: { reviews, scope, base, intent, effort }`, adding `local: true` only in local mode and omitting absent fields. Name any review in `failed`.

- Local: offer all confirmed findings in scope, regardless of when the problem arose.
- Branch: offer only `introduced` findings. List `pre_existing` findings separately as follow-ups and retain them for the final report.

End the round when there is nothing to offer.

## Pick

List every eligible finding as a bullet `id · severity · review · title — file:line`, with two sub-bullets. For a bug, `Before: <failure scenario>` and `After: <expected>`; for any other finding, `Before: <problem>` and `After: <fix>`; add the quoted rule for a rule break. When the failure runs through several steps or states, show before and after as a side-by-side plain-text diagram following `../change-writing/DIAGRAMS.md`.

When the workflow tools are available, ask which findings to fix with `AskUserQuestion`:

- First question, single choice: `Fix all (N)`, `Pick findings`, `Skip this round`, `Stop`. The list above already shows the findings, so the question text is only `Which <round> findings should I fix?`.
- For `Pick findings`, ask multiSelect questions of up to 4 findings each, at most 4 questions per call, ordered by severity; repeat calls until every finding was offered. Each question needs two options, so pair a lone finding with `None`. Option label: `F3 · title`; description: the problem sentence.
- Text the user types under "Other" is direction for the fixes: pass it as `note`. A finding the user disputes there is dropped.

## Fix

Before delegating or applying local fixes, choose the checkout under the shared worktree rules. Stay in the reviewed checkout when those rules permit it. Otherwise, for a clean checkout, enter a linked worktree at the reviewed commit and verify `HEAD` before continuing there. If the reviewed files include local edits or the commit differs, stop and ask where to apply the fixes. Leave the original edits in place.

Run `review-fix` with `args: { findings, note, effort }`, adding `local: true` only in local mode. Pass the chosen findings exactly as returned. Keep one outcome per finding for the final report.

## Without workflows

When `review-find` or `review-fix` is unavailable, skip the workflow calls and follow the same rounds and selection rules in this session:

- The session's own reasoning effort applies. When the arguments name a level, tell the user it has no effect here.
- For design, follow [Architecture and domain review](../codebase-design/SKILL.md#architecture-and-domain-review). Apply `review-correctness` for correctness and consistency, and the `test-design` review procedure for tests. Verify each finding against the code or a focused test. Leave full checks and mutation testing to the final step. Only in branch mode, compare with the merge base of `base` and `HEAD` to mark findings `introduced` or `pre_existing`.
- Ask in plain text, offering all, a list of IDs, skip or stop. Wait for the reply.
- Choose the checkout as in Fix above, then fix chosen findings in order. Verify each with focused tests and commit it separately using the commit skill. Preserve existing edits and staged changes. If a local fix cannot be committed in isolation, leave it uncommitted and report why. Report blocked fixes and findings already resolved by earlier fixes.
