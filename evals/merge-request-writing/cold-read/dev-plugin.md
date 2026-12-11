The problem we're solving is that the development setup installs a formatter plugin that no configuration or command uses.

## The unused plugin leaves the development setup

- The plugin appears only in the development dependency list and lock file.
- This change removes those two entries.
- Application dependencies and runtime behaviour stay the same.
