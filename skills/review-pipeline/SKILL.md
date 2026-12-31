---
name: review-pipeline
description: Review a branch in rounds (design, then code and tests, then commits), let the user pick findings, fix and commit them, then push. Use when asked to run the review pipeline, review "ccc", or review and fix a branch.
---

# Review Pipeline

Review from the largest changes to the smallest, so each round's fixes land before the next round reads the code: design first, then code and tests, then the commits that hold it all. Two saved workflows do the agent work; this skill holds the gates, because a workflow cannot ask the user anything while it runs.

## Steps

A leading `low`, `medium`, `high`, `xhigh` or `max` in the arguments sets the agents' reasoning effort: pass it as `effort` in both workflows' `args`. Without one, leave `effort` out.

1. Work in the branch's checkout. Find the target branch (the MR target, else the default branch) and run `git fetch origin`. When the user passes an MR, read its description with `glab mr view <iid> -F json` (the `description` field) to pass as `intent`. Done when you hold a base ref such as `origin/main` and the tree has no uncommitted changes the fixes could mix with; report any it has and stop.
2. Run the design round: the findings round below with `reviews: ["design"]`.
3. Run the code round: the findings round with `reviews: ["cc", "tests"]`, on the code the design round left.
4. Run the commit round. First start the final checks as one background command: the full test suite, then, when the project uses mutation testing, one mutation run scoped to the modules the branch changed. Then invoke the review-wc skill on the branch against the base. Present its findings and proposed commit series, and ask whether to apply the series. On approval, rewrite the branch to that series with a non-interactive rebase, keeping the final tree identical (`git diff <old head> HEAD` is empty), and reword messages through the commit skill. Done when the branch matches the approved series, or the user declined it.
5. Report, answer first: the commits on the branch (`git log --oneline <base>..HEAD`), then each finding left `blocked` or `no_change_needed` with its reason, then the `pre_existing` follow-ups. Then the results of the final checks step 4 started, once they finish. End with the push question naming branch and remote, and wait for `go`. Push with `--force-with-lease` when step 4 rewrote commits already on the remote. After the push, when the branch has an open MR, compare its description with the new diff and propose an update through the merge-request skill.

## Findings round

1. Run the `review-find` workflow with `args: { reviews, base, scope, intent, effort }`, where `scope` narrows the review only when the user named files or a concern, and `intent` is the MR description from step 1, when there is one. Done when it returns `findings`; name any review listed in `failed`. With no `introduced` findings, list any `pre_existing` ones and end the round.
2. List every `introduced` finding as a bullet `id · severity · review · title — file:line`, with two sub-bullets. For a bug, `Before: <failure scenario>` and `After: <expected>`; for any other finding, `Before: <problem>` and `After: <fix>`; add the quoted rule for a rule break. When the failure runs through several steps or states, show before and after as a side-by-side plain-text diagram following `../change-writing/DIAGRAMS.md`. List `pre_existing` findings after them as follow-ups for a separate MR; they are not offered for fixing in this branch. Then ask about the `introduced` findings with AskUserQuestion:
   - First question, single choice: `Fix all (N)`, `Pick findings`, `Skip this round`, `Stop`. The list above already shows the findings, so the question text is only `Which <round> findings should I fix?`.
   - For `Pick findings`, ask multiSelect questions of up to 4 findings each, at most 4 questions per call, ordered by severity; repeat calls until every finding was offered. Option label: `F3 · title`; description: the problem sentence.
   - Text the user types under "Other" is direction for the fixes: pass it as `note`. A finding the user disputes there is dropped.
   Done when you hold the chosen findings, or the user skipped the round or stopped the pipeline.
3. Run the `review-fix` workflow with `args: { findings, note, effort }`, passing the chosen findings exactly as `review-find` returned them; one agent fixes them in order, one commit each. Done when it returns one outcome per finding; carry the outcomes into the final report.

## Without workflows

When the Workflow tool is missing (pi), keep the steps and rounds, and do the workflow work in this session:

- Find: apply each review skill named for the round in turn (`design` is codebase-design, `cc` is review-cc, `tests` uses the `test-design` review procedure), and keep only findings you checked, marked `introduced` or `pre_existing` against the base.
- Pick: list the findings as above and ask in plain text which to fix, offering all, a list of ids, skip, or stop; wait for the reply.
- Fix: fix the chosen findings one at a time, each verified and committed through the commit skill before the next.
