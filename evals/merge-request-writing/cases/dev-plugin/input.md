Approved why:

The problem we're solving is that the development setup installs a formatter plugin that no configuration or command uses.

Source facts:

- The plugin appears only in the development dependency list and lock file.
- No formatter configuration names the plugin.
- No repository command loads the plugin.
- The change removes the dependency and its lock-file entry.
- Application dependencies and runtime behaviour do not change.
