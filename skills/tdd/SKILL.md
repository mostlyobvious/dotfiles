---
name: tdd
description: Test-driven development. Use when the user wants to build features or fix bugs test-first, mentions "red-green-refactor", or wants integration tests.
---

# Test-Driven Development

## Before the first test

1. Read the principles in the `test-design` skill and apply them to every example. Save its review procedure for the end.
2. Identify the next behaviour in the project's language. Respect decisions recorded for the area you're changing.
3. Choose where to exercise the behaviour. For each interface under test, note what it catches and what it misses. Follow the approved plan or existing tests; ask only when neither settles the choice. Use `codebase-design` when deciding what the interface should expose.

## Red → green

1. Search for an example that already covers the behaviour. Sharpen it if possible; add a test only for behaviour no example shows.
2. Run the test and confirm it fails for the expected reason.
3. Write only enough production code to pass that test. Run it again to confirm it passes.
4. Choose the next behaviour using what the last cycle taught you. Repeat one test and one implementation at a time.

## After all examples pass

Refactor with the tests green. Follow the `test-design` review procedure for every changed test. Resolve the findings and rerun the scoped tests before completing the change.
