The project's mutation gate fails. The current directory holds:

- source/: the project at the failing commit, including the mutmut configuration in pyproject.toml and the tests
- mutants/: one file per surviving mutant, as `mutmut show <name>` prints it

You can read files and nothing else; you cannot run tests or mutmut.

Follow the instructions below. Return one finding per surviving mutant through structured output, with its classification, the smallest change that resolves it, and the evidence for both.
