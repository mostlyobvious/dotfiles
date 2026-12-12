# Agent hooks

`agent-hooks` provides the shared policy and worktree lifecycle used by Claude
Code and pi. It builds three native executables:

- [`agent-guard`](bin/agent-guard) inspects shell commands before execution and
  adds reminders after selected tool calls.
- [`agent-worktree`](bin/agent-worktree) creates linked worktrees, stops
  worktree-local devenv services after the last agent session releases them,
  lists the worktrees where agent sessions currently work, and tells a Neovim
  opened on such a worktree what its agent is doing.
- [`mr-cold-read`](bin/mr-cold-read) has a model read an MR description with
  no other context and records the read the guard requires before publishing.

The agent integrations translate host events into JSON. The Ruby code owns the
behaviour, so Claude Code and pi apply the same rules.

## Architecture

```text
Claude Code hooks                         pi extension
       │                                      │
       └──────────── JSON events ─────────────┘
                              │
                 ┌────────────┴────────────┐
                 ▼                         ▼
           agent-guard               agent-worktree
     decisions + session facts    stateful coordination
                 │                         │
       exit status / reminder       Git, devenv, state file
```

Both executables read one JSON event from standard input. Blocking messages and
operational errors go to standard error and name the safe next command or host
tool when one exists. `agent-guard` can also return a JSON reminder on standard
output; `agent-worktree` returns a created worktree path or the review targets
on standard output.

## Dotfiles integration

[`modules/profiles/darwin-home.nix`](../modules/profiles/darwin-home.nix)
imports both [`modules/claude.nix`](../modules/claude.nix) and
[`modules/pi.nix`](../modules/pi.nix), so every Darwin home profile installs the
hooks.

For Claude Code, [`modules/claude.nix`](../modules/claude.nix) builds the hook
packages and links their executables to stable paths under `~/.claude/hooks/`.
It also adds `mr-cold-read` to the home profile, so both agents run it by name.
[`config/claude/settings.json`](../config/claude/settings.json) registers those
paths for shell, Artifact, EnterWorktree, and Linear pre-tool checks, for
prompt, post-tool (Bash, Write, Edit, Skill), worktree creation, activity,
finished-response, notification, and session-end events, and blocks the tool
call when the guard itself fails. Each `make switch` merges that file into the
writable `~/.claude/settings.json`, with the repository's values winning, so a
hook change reaches Claude Code at the next switch. Claude passes the
worktree name in `EnterWorktree`'s `name` parameter, for new and existing
worktrees alike, so the `WorktreeCreate` hook returns the managed path under
`~/Code/worktrees` without the approval prompt that `path` entry outside
`.claude/worktrees/` requires.

For pi, [`modules/pi.nix`](../modules/pi.nix) adds both executables to pi's
`PATH` and links [`config/pi/extensions/`](../config/pi/extensions/) to
`~/.pi/agent/extensions`. Pi loads
[`agent-guard.ts`](../config/pi/extensions/agent-guard.ts), which translates pi
events into the same JSON the Claude Code hooks send: the prompt, Bash and
Linear MCP calls, successful Bash, Write and Edit results, a read of the change-writing,
merge-request, or commit skill as a Skill result, and session end. It invokes the
appropriate executable by name and injects guard reminders into tool results.
Its `enter_worktree` tool creates or reuses the managed worktree, then forks
the current pi session there so later commands start in the worktree.

[`packages/agent-guard.nix`](../packages/agent-guard.nix),
[`packages/agent-worktree.nix`](../packages/agent-worktree.nix), and
[`packages/mr-cold-read.nix`](../packages/mr-cold-read.nix) compile the Ruby
entry points with Spinel and install standalone executables. `make switch`
builds and activates the packages through Home Manager.

## Guard flow

[`AgentHooks::Guard`](lib/agent_hooks/guard.rb) has three paths:

1. A pre-tool event parses the shell source once and evaluates an ordered list
   of policies. The first blocking decision supplies exit status `2` and the
   reason shown to the agent. A block in a session also appends a JSON line
   to `~/.local/state/agent-guard/blocks.jsonl` with the time, session, tool,
   working directory, tool input, reason, and the name of the policy that
   blocked. Claude Code events also add the model that ran the call. Claude Code's telemetry records that a hook rejected a call but not
   why, so this log is the place to rank which policies trip most. The user's
   next message in that session follows as a `reply` line, which shows whether
   the user approved, redirected, or overruled the block. The local collector
   ships the block lines, but not the replies, to ClickHouse as
   `agent_guard.block` events.
2. A post-tool event recognizes actions that require a follow-up, such as a Git
   push or an edit to a Markdown file whose name contains `desc`, and returns
   additional context to the
   agent. A use of the commit or merge-request skill returns the text of
   `~/.claude/skills/change-writing/SKILL.md` instead and counts as a use of
   change-writing, so agents skip a separate Skill call that they often
   forgot before a commit.
3. Prompt, post-tool, post-compact and session-end events update the session's
   facts. pi sends post-compact after compaction summarizes earlier skill
   reads, so the skills must be read again; Claude Code re-attaches invoked
   skills after compaction and sends no such event.

[`guard/facts.rb`](lib/agent_hooks/guard/facts.rb) keeps what the policies
need to know about the session, recorded at the moment it happens rather than
reconstructed from a transcript: the latest prompt, the last command blocked
pending `go`, whether the change-writing and merge-request skills have been
used, the files written or edited since, and the description files read by
`mr-cold-read` that the user has not yet answered. Facts live at
`~/.local/state/agent-guard/<session>.json`, updated under an exclusive lock
and replaced atomically, and are deleted when the session ends. An event
without a session id runs against empty facts, so it blocks whatever needs an
approval or the skill.

[`guard/shell_command.rb`](lib/agent_hooks/guard/shell_command.rb) turns shell
source into normalized command invocations. It parses with `shfmt --to-json`
and walks the tree, so every simple command is found wherever it sits: in
chains and pipelines, loops and conditionals, subshells, functions, heredocs,
and inside `$(...)`, backtick and `<(...)` substitutions, which are inspected
as commands of their own. Words keep quoting resolved, `$var` as a literal
`$var`, and a substitution as the marker `$(...)`. `env`, leading variable
assignments, and `git -C` are normalized away for policy checks, and a guarded
tool called by path, such as `/usr/bin/git`, counts as the tool itself.
`command`, `exec`, `nohup`, `devenv shell` and `devenv exec` are unwrapped to
the command they run. The string given to `bash`, `sh`, or `zsh` with `-c` is
parsed as more commands, and so is a `.sh` script the command runs, found
relative to the working directory and read once even when scripts call each
other. Every policy sees a script's commands; only the worktree rules, which
track where the session itself runs, look at the typed command alone. A command
is rejected when shfmt cannot parse it, when its name comes from a
substitution, or when a substitution feeds `git`, `glab`, `gh`, `mr-describe`,
`sed`, `perl`, `devenv`, `cd`, a shell, or a `.sh` script, because the guard
cannot know the arguments those policies would check. A command that only
reads accepts substitutions after its literal name and subcommand: Git's
`diff`, `log`, `show`, `status`, `merge-base`, `rev-parse`, `rev-list`,
`ls-files`, `ls-tree`, `cat-file`, `describe`, `blame` and `shortlog`,
and `glab` and `gh` `view`, `diff` and `list`.

[`guard/policies.rb`](lib/agent_hooks/guard/policies.rb) keeps each rule
independent while preserving policy order:

1. reject commands the guard cannot inspect: unparseable syntax, substituted
   command names, and substitutions fed to inspected commands;
2. protect Git and merge-request operations; a hard reset, `git checkout .`,
   or `git restore .` requires approval only when Git reports tracked index
   or worktree changes, and `git restore --staged .` without `--worktree`
   only unstages, so it needs none; a forced `git clean` remains blocked; after the user's next
   message is `go`, one command blocked for the same reason passes, whatever
   its wording, and a `go` given before the first attempt unlocks one hard
   reset or one push to a protected branch;
3. reject substitutions fed to inspected commands inside a script, after the
   Git rules so their more specific advice comes first;
4. reject in-place shell edits;
5. require detached devenv startup from the worktree root, once per session
   and worktree until `devenv down`;
6. require Python project commands in managed worktrees to run through
   `devenv shell --` when the repository has `devenv.nix` and the current path
   belongs to a `pyproject.toml` or `uv.lock` project;
7. require `uv run` in a main checkout to use both `--no-sync` and `--locked`,
   including commands wrapped by `devenv`, while preserving the dotfiles
   main-checkout exception;
8. require the change-writing skill before commits, MR/PR publication,
   Artifact publication, and Linear prose publication; an MR description
   file (`mr-describe`'s argument or `--description-file`, or any `*desc*.md`
   when the command names no file)
   written or edited after the skill's last use blocks until the skill is
   used again; MR/PR publication also requires the merge-request skill; a
   commit with `--no-edit`, `--fixup`, or `-C`/`--reuse-message` keeps an
   existing or Git-written message and needs neither the skill nor a
   message file; an MR/PR edit counts as publication only when it sets a
   title or description, and a command with `--help` or `-h` never does;
9. require GitLab MR creation through a script that passes the description
   with `--description-file` and disables squash;
10. require commit message files and validate their format;
11. reject Claude or Anthropic credit (co-author trailers, "Generated with
   Claude Code") in a commit command, in a commit message file (`-F`, `--file`, or a combined flag such as `-aF`), in the
   file given to `mr-describe` or `--description-file`, and in such files
   named by an MR script;
12. pass those same files through the change-writing linter, Markdown files by
   path so description-only rules apply and other files as a draft; any alert
   blocks; the description-only rules include a length budget of 300 words
   of prose, 12 list items, 5 sections, and 40 words per list item;
13. require a current cold read of every MR description file a non-Git command
   publishes, and a user reply after that read (see [Cold read](#cold-read));
14. enforce worktree creation and entry through the session host for the
   session's own repository, and reject branch switching inside linked
   worktrees, while `git checkout <ref> -- <paths>` restores files; the guard rewrites `EnterWorktree`'s `path` under
   `~/Code/worktrees` to `name` through `updatedInput`, because Claude Code
   accepts `path` only under `.claude/worktrees`; from inside a worktree,
   where Claude Code accepts `name` only after `ExitWorktree`, the guard
   blocks that `path` and names both calls; another repository's
   worktree is created with
   `git -C <repository> worktree add ~/Code/worktrees/<repository>/<name>` and
   entered with `cd`; under Claude Code, reject Git aimed at the main checkout
   from one of its linked worktrees, and name `git fetch origin` plus
   `git show origin/<branch>:<path>` as the replacement.

The Python environment policy covers `uv`, Python interpreters, pytest, Ruff,
Pyright, and mutmut. It leaves `uv tool`, `uvx`, and Python commands outside a
detected Python project unchanged. In a main checkout, only `uv run` is guarded;
`--no-sync --locked` preserves both the environment and lockfile for read-only
inspection.

The explicit dispatch in `Policies.evaluate` is intentional. Spinel must see
calls to the nested policy modules when it compiles the native executable.

### Cold read

[`AgentHooks::ColdRead`](lib/agent_hooks/cold_read.rb) gives an MR description
to Sonnet with no session, diff, tools, or settings. The model reports what to
cut, what points at the author's work, what it could not follow, and prose it
had to simulate, then replays one concrete input through the old and new
behaviour. The report must match a JSON schema; findings never block.

```text
mr-cold-read mr-description.md ──► Sonnet sees the description only
        │
        ├── valid report ──► print report, save copy, append cold-reads.jsonl
        ├── failure ───────► exit 1, append cold-reads.jsonl, no copy
        │
        ▼
mr-describe 42 mr-description.md
        │
        ▼
agent-guard: file equals copy and user replied since the read?
        ├── yes ──► publish
        └── no ───► block
```

The copy lives at `~/.local/state/agent-guard/cold-read/<real path>`. Comparing
the file with it catches every later edit, including shell edits the guard
cannot see as Edit or Write calls. The reply requirement means a read that runs
after approval returns its findings to the user first.

Each read appends its outcome (`ok`, `reader_failed`, or `invalid_report`),
duration, session, and finding counts, but no quoted text, to
`~/.local/state/agent-guard/cold-reads.jsonl`. The local collector ships those
lines to ClickHouse as `agent_guard.cold_read` events.

## Worktree flow

[`AgentHooks::Worktree`](lib/agent_hooks/worktree.rb) dispatches lifecycle
events and coordinates focused internal modules:

- [`Creator`](lib/agent_hooks/worktree/creator.rb) discovers the main checkout
  and creates or reuses the named branch under
  `~/Code/worktrees/<repository>/<name>`.
- [`Devenv`](lib/agent_hooks/worktree/devenv.rb) recognizes successful
  `devenv up` commands and stops services with `devenv down`.
- [`LeaseDecider`](lib/agent_hooks/worktree/lease_decider.rb) decides ownership
  transitions without reading files or running commands.
- [`Presence`](lib/agent_hooks/worktree/presence.rb) records the managed
  worktree each session works in, with its status, and lists the active ones.
- [`Review`](lib/agent_hooks/worktree/review.rb) names a worktree's Neovim
  socket and sends status updates to it.
- [`StateFile`](lib/agent_hooks/worktree/state_file.rb) serializes access to
  persisted ownership and presence state.
- [`CommandRunner`](lib/agent_hooks/worktree/command_runner.rb) provides one
  boundary for Git and devenv subprocesses.

```text
successful devenv up
        │
        ▼
claim lease for session + worktree
        │
        ├── activity or heartbeat ──► refresh lease
        │
        └── session end / expiry ───► release lease
                                           │
                                  last owner released?
                                           │ yes
                                           ▼
                                      devenv down
```

A worktree can have several owning sessions. `agent-worktree` stops its devenv
services only after all leases disappear. This prevents one session from
stopping services still used by another. Activity refreshes existing leases;
leases expire after seven days so an interrupted session cannot retain services
forever.

State lives at `$XDG_STATE_HOME/agent-worktree/state.json`, or
`~/.local/state/agent-worktree/state.json` when `XDG_STATE_HOME` is unset.
Updates take an exclusive file lock and replace the JSON file atomically. A
failed `devenv down` leaves the root in state with no owners, allowing the next
event to retry cleanup. The loader also migrates the earlier session-oriented
state shape.

### Review targets

The `ae` Fish function in [`modules/fish.nix`](../modules/fish.nix) opens
Neovim in the worktree an agent works in. Ghostty types `ae` into the focused
shell on `Cmd+Shift+E`. `ae` sends a `ReviewTargets` event and receives one
line per target: the Neovim socket path, the worktree root, and the session's
status, separated by tabs.

```text
{"hook_event_name": "ReviewTargets", "cwd": "/Users/me/Code/backend", "root": null}
        │
        ▼
~/.local/state/agent-nvim/9a4ef0fefdd059ad.sock<TAB>/Users/me/Code/worktrees/backend/feature<TAB>working
```

Every prompt, tool result, and heartbeat records the session's worktree from
the event's `cwd`. A session is a target under these rules:

- Its `cwd` was last seen under `~/Code/worktrees/<repository>/<name>`. Main
  checkouts record nothing, and later activity elsewhere keeps the recorded
  worktree.
- The worktree name differs from Claude Code's subagent pattern, `agent-a`
  followed by 16 hexadecimal digits. Subagent events carry the parent's session
  identifier, so recording them would move the parent out of its own worktree.
- The session sent an event within the last four hours and has not ended. The
  window drops sessions that crashed without a `SessionEnd` event.
- The worktree directory still exists.

Targets are listed most recently active first. Inside a repository, only that
repository's worktrees are listed, because a Ghostty split starts in the main
checkout the agent started from. Outside any repository, every target is
listed. A non-null `root` skips the
session lookup and targets that directory's repository root, which opens
checkouts no session works in, such as `dotfiles`.

The socket name is the first 16 hexadecimal digits of the root's SHA-256, kept
short because macOS limits socket paths to 104 bytes. `ae` attaches a second
Neovim UI when the socket responds. Otherwise it starts Neovim in the worktree,
through `devenv shell --` when the worktree has a `devenv.nix`, so language
servers come from the worktree's environment. The shell itself stays in its
directory: a devenv shell started by devenv's Fish hook ends the running
command line as soon as the shell leaves its project.

### Review pane updates

Each recorded event also sets the session's status:

| Event                                                              | Status    |
| ------------------------------------------------------------------ | --------- |
| `UserPromptSubmit`, `PostToolUse`, `Heartbeat`                     | `working` |
| `Stop`, `StopFailure`, `Interrupt`, `Notification` (`idle_prompt`) | `idle`    |
| `Notification` (`permission_prompt`)                               | `waiting` |
| `SessionStart`, any other `Notification`                           | unchanged |

pi sends `Stop` when its agent settles. pi reports no permission prompts, so a
pi session is never `waiting`.

When the worktree's socket file exists, the hook starts
`nvim --server <socket> --remote-expr` with a call to `update(<status>)` in
[`agent_review.lua`](../config/nvim/lua/agent_review.lua) and exits without
waiting for the reply, so a Neovim that is slow to answer cannot delay the
agent. `SessionEnd` sends an empty status. Without a socket file the hook sends
nothing, because the review pane is optional. `ae` passes the listed status to
a Neovim it starts, which would otherwise show none until the next event.

`update` shows the status in the status line and, at most once per 100 ms,
refreshes the review against the merge base of `origin/HEAD` and `HEAD`:

- `checktime` reloads the buffers shown in a window. A buffer with unsaved
  edits keeps them, and Neovim reports that its file changed on disk.
- Gitsigns marks changes against the merge base, and an open Diffview reloads.
  `<leader>d` opens Diffview against the same base.
- A quickfix list titled "Agent changes" lists the files that differ from the
  merge base, plus untracked ones. Later refreshes replace that list in place,
  leaving the selected quickfix list and the windows as they are.

### Worktree creation

Worktree creation follows these rules:

- Resolve the main checkout through Git's common directory instead of assuming
  the current directory is the main checkout.
- Keep the `dotfiles` repository in its main checkout.
- Start new branches from `origin/HEAD` when available, falling back to `HEAD`.
- Attach an existing local branch instead of trying to recreate it.
- Check out a branch that exists only as `origin/<name>` as a local branch
  tracking it.
- Reuse an existing named worktree when Git registers it with the same main
  checkout; reject a colliding path from another repository.
- Run `devenv allow` when the new worktree contains `devenv.nix`; authorization
  failure reports an error but keeps the successfully created worktree.
- Print the destination and let the session host move the whole session there.
  A shell `cd` would affect only one command and leave later commands in the
  original checkout.

## Design choices

### One policy implementation serves both agents

Claude Code and pi expose different hook APIs. Their adapters translate events
and keep policy in Ruby. This avoids two sets of regular expressions and
lifecycle rules drifting apart.

### Guarding and lifecycle remain separate executables

Command policy is latency-sensitive and keeps only per-session facts. Worktree
management owns cross-session state and subprocess cleanup. Separate entry
points keep those failure modes and interfaces independent while sharing the
same packaging and test environment.

### Facts are recorded when they happen

Approval and skill use used to be reconstructed from Claude Code's transcript
file, whose record shapes are not a documented contract, while pi's adapter
tracked the same facts in memory, so the two hosts enforced different
semantics. Both hosts now send the guard the events that carry those facts,
and the guard stores them itself. The transcript is never read.

### Decisions stay separate from effects

`LeaseDecider` receives a state snapshot and emits state transitions. File
locking, process execution, Git discovery, and devenv control sit behind small
modules. Tests can constrain lifecycle behaviour without starting real
services, while process-level tests still verify the executable boundary.

### Worktree services use leases rather than process identity

Agent processes can restart or miss shutdown hooks, and several sessions can
share one worktree. Timestamped per-session leases model the ownership that
matters directly and permit both concurrency and eventual cleanup.

### Native binaries keep deployment self-contained

The source remains ordinary Ruby for readable unit tests. Nix compiles each
entry point with Spinel so installed hooks do not depend on a user Ruby runtime.
The flake check runs the unit suite under CRuby, builds all three executables,
runs the process-level tests against the compiled `agent-guard` and
`agent-worktree`, and checks Syntax Tree formatting. Mutation testing runs
separately through `make mutant`.

## Changing the hooks

Keep host adapters limited to event translation. Add policy to
[`guard/policies.rb`](lib/agent_hooks/guard/policies.rb), lifecycle decisions to
[`worktree/lease_decider.rb`](lib/agent_hooks/worktree/lease_decider.rb), and
side effects to the matching boundary module. Run the repository check from the
dotfiles root:

```sh
make check   # tests, formatting, and native binaries
make mutant  # mutants in subjects changed since HEAD^
```

Run mutant with `MUTANT_JOBS` unset, as the target does: mutant 0.17.1
resets `coverage_criteria` to its defaults when that variable is set, so
timeouts would pass as kills.
