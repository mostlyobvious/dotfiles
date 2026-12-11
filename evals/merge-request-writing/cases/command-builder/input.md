Approved why:

The problem we're solving is that deployment commands are assembled as strings, so quoting mistakes appear only when the shell runs them.

Source facts:

Before:

```python
command = "deploy --service " + service + " --label '" + label + "'"
run(command)
```

After:

```python
command = ["deploy", "--service", service, "--label", label]
run(command)
```

- With the old string, the label `team's release` closes the single-quoted label early and the shell rejects the command.
- The runner now passes each list item directly to the deployment executable and does not invoke a shell to split the command.
- Service and label values reach the deployment command unchanged.
- The deployment executable and flags stay the same.
- Existing tests cover spaces and apostrophes in labels.
