---
name: merge-stack
description: Queue a stack of GitLab merge requests on a merge train in dependency order. Use when asked to merge a stack, merge a train, or enqueue stacked MRs.
---

# Merge Stack

Queue the whole stack on one merge train and stop. GitLab runs the pipelines and merges from there.

Run every `glab api` call from the project's checkout, so `:id` resolves to that project.

## Procedure

1. Resolve the open stack from the given MR. Follow target branches towards `main` and source branches away from it. Show the chain in dependency order as `main ← !A ← !B ← !C`.
2. Read each MR with `glab api projects/:id/merge_requests/<iid>`, its approvals with `.../approvals`, and its reviewers with `.../reviewers`. Every MR must have:
   - `state` `opened` and `draft` false;
   - `approved` true on the approvals response, and no reviewer in state `requested_changes`;
   - the same `project_id`, with `source_project_id` equal to `target_project_id`.

   Record each MR's `sha`; this reviewed SHA is the one supplied when enqueueing. When any MR fails a check, stop and report which MR and which check.
3. Read the project with `glab api projects/:id`. When `merge_pipelines_enabled` or `merge_trains_enabled` is false, stop and give this command for the user to run:

   ```bash
   glab api --method PUT projects/:id \
     -F merge_pipelines_enabled=true \
     -F merge_trains_enabled=true
   ```

4. Find each MR's connected Linear issue from the issue ID in its title, branch, or description, and record the issue's current status.
5. Present the plan and wait for `go`. For each MR, in dependency order, show its title, current and new target branch, reviewed SHA, `remove_source_branch=true`, the Linear issue with its status, and the exact retarget and enqueue commands from steps 6 and 7.
6. After `go`, retarget each MR, one call per MR:

   ```bash
   glab api --method PUT projects/:id/merge_requests/<iid> \
     -f target_branch=main \
     -F remove_source_branch=true
   ```

   A retarget starts a new merged-results pipeline, and while it runs GitLab answers an enqueue by setting auto-merge instead of adding the MR to the train. An MR left off the train conflicts once an earlier MR merges, because a fast-forward or rebase `merge_method` rewrites the earlier MR's commits. Wait in the background until every MR's `detailed_merge_status` reads `mergeable`. When any MR settles on another status, such as `ci_must_pass` after a failed pipeline or `conflict`, stop and report the MR and status.
7. In dependency order, enqueue each MR with its reviewed SHA, one call per MR:

   ```bash
   glab api --method POST projects/:id/merge_trains/merge_requests/<iid> \
     -F auto_merge=true \
     -F squash=false \
     -f sha=<reviewed-sha>
   ```

   GitLab rejects the call when the source branch moved past the reviewed SHA; stop and report the MR. `glab mr merge` uses the general merge endpoint, which can bypass the merge train on GitLab before 19.1, so enqueue only through this endpoint.

   After each call, read `glab api projects/:id/merge_trains/merge_requests/<iid>` before enqueueing the next MR. A 404 means GitLab set auto-merge without adding the MR to the train; stop and report the MR with its `detailed_merge_status`, leaving auto-merge set and the later MRs unqueued. Warn that the MR can still merge once its checks pass, and give the user the command that cancels it (before GitLab 19.5 the endpoint is `cancel_merge_when_pipeline_succeeds`):

   ```bash
   glab api --method POST projects/:id/merge_requests/<iid>/cancel_auto_merge
   ```

8. Confirm each MR's place. An MR has merged when its `state` reads `merged`. Otherwise find it in `glab api "projects/:id/merge_trains?scope=active&sort=asc"`, where ascending train IDs give queue order. Report any MR in neither place with its `detailed_merge_status`.
9. Re-read each connected Linear issue and confirm its status matches the recorded one. Report a changed status with both values; write nothing to Linear.
10. Report each MR as merged or queued with its train position, then stop. GitLab and the user own the pipelines, deployments, and production checks that follow.
