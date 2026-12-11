The problem we're solving is that completed-status shares add up to less than 100% when a run also contains jobs with no completed status.

## Completed statuses currently use the run total

The calculation counts the jobs under each completed status and then uses the total number of jobs in the run as the denominator. This means jobs that are still running remain in the denominator even though they cannot appear in a completed-status bucket. The new calculation instead totals the completed-status buckets and uses that total as the denominator. Runs without incomplete jobs keep the same percentages.

A display limit can omit a returned status. Because the denominator uses the returned buckets, an omitted status also drops out of the denominator and inflates the displayed statuses.
