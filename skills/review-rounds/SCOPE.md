# Review scope

An explicit scope takes precedence: a path, a concern, a comparison, a document, the whole project, or a PR or MR. Otherwise take the first case that applies:

1. Local changes, when `git status --short --untracked-files=all` lists any. Review staged and unstaged edits, deletions and nonignored untracked files. Without a first commit, review the files as they stand.
2. The branch, when it is not the default one and `HEAD` has commits its target lacks. Review `git diff <base>...HEAD`, where `base` is the PR or MR target, else the remote default branch such as `origin/HEAD`, else the local default branch.
3. Neither. A code review takes the whole project. A review of commits or prose takes the commits missing from the remote default branch; when there are none, stop and ask for a comparison.
