---
name: clickhouse-benchmark
description: Measure ClickHouse queries with the server's own numbers. Use when comparing query plans, settings or SQL rewrites on a replica, proving a rewrite returns the same rows, chasing a query's memory or run time, checking a deployed change against production query spans, or putting before/after numbers in a commit or MR.
---

# ClickHouse Benchmark

A number ships only when it clears every check below. Otherwise report it as noise, or name the check it fails.

Pick the branch:

- Lab: run variants yourself against a replica, before merging. The sample is a few chosen cases.
- Production: compare query spans before and after a deploy. The sample is every real run.

Each question gets its own short script in the scratchpad, never in the repository, run through the project's credential wrapper (for example `devenv shell -- secretspec run -- python <script>`).

## Procedure

1. Name the comparison in one sentence: the query or operation, the variants (settings, SQL text, code paths, or before/after a deploy), and the metric (peak memory, server time, rows read).
2. Fix the decision rule before looking: the smallest change that matters, such as 10% peak memory, and for Production the test from statistics-pitfalls (durations and memory are skewed: Mann-Whitney or a t-test on logs).
3. Choose the sample. Lab: the largest realistic input (the organisation, window or id list that failed or costs most), one ordinary case and one edge case such as no window, sizes read from the data. Production: equal windows either side of the deploy, long enough for each operation to reach about 50 runs.
4. Build a tight loop. Lab: one command per variant printing one line (rows, peak memory, rows read, bytes read, server time), with variant settings as `key=value` arguments. Production: one query per metric that returns n, p50, p95 and p99 per operation and window.
5. Lab: prove equality before speed (see Equality). A variant that returns different rows is a different query, not a faster one. Production spans carry no rows to compare.
6. Measure. Lab: at least 5 runs per variant, alternating which runs first; report the median and the range. Production: run the test fixed in step 2 per operation.
7. Explain the winner with EXPLAIN (see Plans), or run each CTE alone to find the part that holds the memory or reads the rows.
8. Apply every section under "Checks", marking each pass, fail or not applicable.
9. Report a table, one row per case or operation, cells as `before → after` with n, plus one line saying how the numbers were measured and each failed check that limits the result.

Done when every Lab variant has passed equality on every case, every number carries n and its method, and every check has a mark.

## Numbers

### Lab: `QueryResult.summary`

The response's summary header from clickhouse-connect. It needs no grants, so it works for a read-only user.

| Key | Meaning |
| --- | --- |
| `memory_usage` | Peak memory of this query on the server |
| `read_rows`, `read_bytes` | What the query read from storage |
| `result_rows`, `result_bytes` | What it returned |
| `elapsed_ns` | Server time; the client's wall time adds transfer and round trips |
| `query_id` | The server's id for this query |

- The driver waits for the end of a non-streaming query, so the summary holds final counts.
- For a variant made of several queries (chunks), sum rows and bytes, and report peak memory as the largest single query's.
- For client-side memory, run each variant in a fresh process and read `tracemalloc` peak or `resource.getrusage(...).ru_maxrss`.
- Tag every probe with `settings={"log_comment": "<project>.bench.<question>"}`.
- Cap every probe with `max_memory_usage` and `max_execution_time` in `settings`, so a bad variant fails alone instead of crowding a shared server.

### Production: query spans in the OTel tables

- Find the project's query span and its attributes first (for storygen: `SpanName = 'storygen.clickhouse.query'`, `SpanAttributes['db.operation.name']`, and the server's counts under `storygen.clickhouse.*`).
- Pin exact `ServiceName` and `SpanName`. The traces table sorts by `(ServiceName, SpanName, Timestamp)`, so a `LIKE` on either scans everything and times out over days.
- Span attributes are strings: read numbers with `toUInt64OrZero(SpanAttributes['…'])`. `Duration` is the client's span time in nanoseconds.
- Group by operation. A mix of cheap and expensive operations moves the overall percentile when the mix shifts, with no query getting faster.
- A query span is rarely a trace root; filtering on an empty `ParentSpanId` returns nothing.

## Equality

- Server side, wrap the query: `SELECT count(), sum(cityHash64(tuple(col1, col2, arraySort(arr)))) FROM (<query>)`. Keep the `tuple`: without it a row containing NULL hashes to NULL and `sum` skips it. Sort array columns; group arrays come back in any order.
- Client side, compare `len` and a SHA-256 over the sorted rows.
- Leave out columns the query fills nondeterministically (`any`, `argMax` over ties, unsorted `groupArray`) and say which.

## Plans

| Statement | Shows |
| --- | --- |
| `EXPLAIN indexes = 1 <query>` | Granules each index keeps; whether a filter uses the sort key or a skip index |
| `EXPLAIN ESTIMATE <query>` | Parts, rows and marks per table before running |
| `EXPLAIN actions = 0, header = 0 <query>` | Plan shape, join order and which side builds the hash table |
| `EXPLAIN PIPELINE <query>` | Parallelism and the processors doing the work |

A filter on a column outside the sort key shows the same granule count with or without it.

## Checks

### The sample represents the load

- Lab cases include the input that failed or costs most. A change measured only on small inputs says nothing about the large ones.
- Production windows have similar traffic: compare n per operation, and flag a window with under a third of the other's runs as underpowered.
- Production windows avoid one-off load such as a monthly scheduled run, unless both windows contain one.

### The server is quiet enough

- A `MEMORY_LIMIT_EXCEEDED` whose message says `(total)` means the server as a whole ran out, usually from other queries. Rerun before blaming the variant; a message naming the query's own limit is the variant.
- On a shared server, a variant's time varies with other load. Alternate variants within one session so load hits both.

### Caches do not pick the winner

- The first run of a query reads cold data from object storage; later runs hit the filesystem cache. Alternate variants, or discard each variant's first run.
- Keep `use_query_cache` off, so a run measures the query rather than a cached result.

### The plan is stable

- Peak memory can vary between runs when the optimiser picks different join sides or algorithms. Report the range; if it is wide, read the plan of each run before trusting the median.
- A setting that wins on one case can lose on another (a spill threshold helps a large group-by and slows a small one). Report every case.

### The numbers mean what they say

- `memory_usage` is the query's peak, not the server's: eight concurrent copies need roughly eight times it.
- `elapsed_ns` excludes transfer; wall time on the client includes it. Name which one each column shows.
- Rows read summed across chunks double-count granules that neighbouring chunks share.

### What the user cannot see

- A read-only user often lacks `system.query_log`, `system.parts` and `system.data_skipping_indices`. The summary and EXPLAIN cover what those would answer; name anything left unverified and who can check it.
