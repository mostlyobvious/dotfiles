The problem we're solving is that completed-status shares add up to less than 100% when a run also contains jobs with no completed status.

## An incomplete job shrinks every completed-status share

A run has three jobs: one Passed, one Failed, and one still running.

| Status | Before: divide by all 3 jobs | After: divide by 2 completed jobs |
| --- | ---: | ---: |
| Passed | 33.33% | 50% |
| Failed | 33.33% | 50% |
| **Sum** | **66.67%** | **100%** |

## Completed statuses divide by their returned total

- Runs without incomplete jobs keep the same percentages.
- A display limit can omit a returned status. The omitted status then drops out of the denominator and inflates the displayed statuses.
