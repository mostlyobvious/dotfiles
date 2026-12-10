You are reviewing a merge request captured as files in the current directory. You can read files and nothing else.

- description.md: the merge request's title and description
- diff.patch: the diff from the merge base to the head
- commits/: one patch per commit, in branch order, each with its message
- source/: the tree at the head commit
- pipeline.json: the CI jobs for the head and their statuses
- failed-job-logs/: the log of each failed job

Apply the review criteria below. Return every finding through structured output. Mark a finding standing when a check you ran on these files confirms it. Mark it unverified when confirming it needs commands or code you cannot run, and give the reason.
