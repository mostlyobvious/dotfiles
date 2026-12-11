Approved why:

The problem we're solving is that completed-status shares add up to less than 100% when a run also contains jobs with no completed status.

Source facts:

- A run contains three jobs.
- Job A completed with status Passed.
- Job B completed with status Failed.
- Job C is still running and has no completed status.
- Before this change, each completed-status bucket divides by all three jobs. Passed is 33.33%, Failed is 33.33%, and the displayed sum is 66.67%.
- After this change, each completed-status bucket divides by the two jobs represented by completed-status buckets. Passed is 50%, Failed is 50%, and the displayed sum is 100%.
- Runs without incomplete jobs keep the same percentages.
- A display limit can omit a returned status; an omitted status also drops out of the denominator and inflates the displayed statuses.
