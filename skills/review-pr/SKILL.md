---
name: review-pr
description: Review and fix a pull request, merge request or branch against its target, then review the commit series and ask before pushing. Use for a PR or MR review, including preparation before opening one.
---

# Review a branch for publication

1. Work in the branch's checkout. Find the target branch (the PR or MR target, else the default branch) and run `git fetch origin`. When given a request, read its description as `intent` (`gh pr view <number> --json body --jq .body` or `glab mr view <iid> -F json`, field `description`). Require a resolved `base` such as `origin/main` and a clean checkout. Report any uncommitted changes and stop.
2. Follow [the shared review rounds](../review-wt/ROUNDS.md) in branch mode. Always pass `base`. Include `intent` when available and `scope` only when the user named files or a concern. Review the current branch against the same base after each round. Only introduced findings qualify for fixes.
3. Start the final checks as one background command: the full test suite, then, when the project uses mutation testing, one mutation run scoped to the modules the branch changed. Then invoke the review-wc skill on the branch against the base. Present its findings and proposed commit series, and ask whether to apply the series. On approval, rewrite the branch to that series with a non-interactive rebase, keeping the final tree identical (`git diff <old head> HEAD` is empty), and reword messages through the commit skill. Done when the branch matches the approved series, or the user declined it.
4. Report, answer first: the commits on the branch (`git log --oneline <base>..HEAD`), then each finding left `blocked` or `no_change_needed` with its reason, then the `pre_existing` follow-ups. Then the results of the final checks step 3 started, once they finish. End with the push question naming branch and remote, and wait for `go`. Push with `--force-with-lease` when step 3 rewrote commits already on the remote. After the push, when the branch has an open PR or MR, compare its description with the new diff and propose an update through the merge-request skill.
