# Agent hooks

Claude Code, pi and Codex share the command guard and worktree lifecycle
in `agent-hooks`. It builds these native executables:

- [`agent-guard`](bin/agent-guard) inspects shell commands before execution and
  adds reminders after selected tool calls.
- [`agent-worktree`](bin/agent-worktree) creates linked worktrees, stops
  worktree-local devenv services after the last agent session releases them,
  lists the worktrees where agent sessions currently work, and tells a Neovim
  opened on such a worktree what its agent is doing.
- [`mr-cold-read`](bin/mr-cold-read) has a model read an MR description with
  no other context and records the read the guard requires before publishing.

The agent integrations translate host events into JSON. The Ruby code owns the
behaviour across all three agents.

## Architecture

```text
Claude Code hooks        pi extension           Codex hooks
       │                       │                     │
       └─────────── JSON events ┴─────────────────────┘
                              │
                 ┌────────────┴────────────┐
                 ▼                         ▼
           agent-guard               agent-worktree
     decisions + session facts    stateful coordination
                 │                         │
       exit status / reminder       Git, devenv, state file
```

Hosts send both executables one JSON event on standard input. `agent-worktree`
also accepts commands from a shell or an agent: `targets` under
[Review targets](#review-targets), `create` and `list` under
[Worktree creation](#worktree-creation), and `remove` and `prune` under
[Worktree removal](#worktree-removal).

Blocking messages and operational errors go to standard error and name the safe
next command or host tool when one exists. `agent-guard` can also return a JSON
reminder on standard output; `agent-worktree` prints a created worktree path or
the result of a command there.

## Dotfiles integration

[`modules/profiles/darwin-home.nix`](../modules/profiles/darwin-home.nix)
imports both [`modules/claude.nix`](../modules/claude.nix) and
[`modules/pi.nix`](../modules/pi.nix), so every Darwin home profile installs the
hooks.

For Claude Code, [`modules/agents.nix`](../modules/agents.nix) builds the hook
packages and links their executables to stable paths under `~/.claude/hooks/`.
`modules/claude.nix` adds `mr-cold-read` to the home profile for every agent.
[`config/claude/settings.json`](../config/claude/settings.json) registers those
paths for shell, Artifact, EnterWorktree, and Linear pre-tool checks, for
prompt, post-tool (Bash, Write, Edit, Skill), failed Bash, worktree creation,
activity, finished-response, notification, and session-end events, and blocks the tool
call when the guard itself fails. Each `rebuild` merges that file into the
writable `~/.claude/settings.json`, with the repository's values winning, so a
hook change reaches Claude Code at the next rebuild. Claude passes the
worktree name in `EnterWorktree`'s `name` parameter, for new and existing
worktrees alike, so the `WorktreeCreate` hook returns the managed path under
`~/Code/worktrees` without the approval prompt that `path` entry outside
`.claude/worktrees/` requires.

For pi, `modules/agents.nix` adds both executables to pi's `PATH`.
[`modules/pi.nix`](../modules/pi.nix) links [`config/pi/extensions/`](../config/pi/extensions/) to
`~/.pi/agent/extensions`. Pi loads
[`agent-guard.ts`](../config/pi/extensions/agent-guard.ts), which translates pi
events into the same JSON the Claude Code hooks send: the prompt, Bash and
Linear MCP calls, Bash, Write and Edit results and failures, a read of the
change-writing, merge-request, or commit skill as a Skill result, and session end. It invokes the
appropriate executable by name and injects guard reminders into tool results.
When a codemode script makes the call, its blocks and reminders go to the
codemode result, because the script may drop what a nested call returns.
Its `enter_worktree` tool creates or reuses the managed worktree, then forks
the current pi session there so later commands start in the worktree.
`exit_worktree` moves the session back to the main checkout and keeps the
worktree. The guard's facts survive both moves, and the pi process changes
directory with the session, so other extensions resolve relative paths in the
same checkout.

[`packages/agent-guard.nix`](../packages/agent-guard.nix),
[`packages/agent-worktree.nix`](../packages/agent-worktree.nix), and
[`packages/mr-cold-read.nix`](../packages/mr-cold-read.nix) compile the Ruby
entry points with Spinel and install standalone executables. `rebuild`
builds and activates the packages through Home Manager.

### Codex

Run `agent-worktree create <branch>` in a repository and use the printed
path as the working directory. Codex reports session activity to the
same worktree tracker as Claude Code and pi. Run
`devenv up -d && echo agent-ok` in the managed checkout. Codex reports
shell output without an exit code, so the tracker checks for the final
`agent-ok` line before claiming a lease. `Stop` marks the session idle.
`SessionEnd` releases its leases.

Use the same suffix for `devenv down`, `git push` and `mr-cold-read`
so the guard can record completion. Run each command separately.

Home Manager links `~/.codex/agent-guard` to the same executable Claude
uses. The `--codex` adapter checks Bash and Linear calls before execution.
It records user replies and releases guard state at session end. After
compaction the guard requires fresh reads of `change-writing` and
`merge-request` for operations that need them. The adapter reads added
and modified paths from the result of `apply_patch` so one patch can
invalidate several description reviews.

Codex can discover a skill without sending the guard a skill event.
Run `cat ~/.agents/skills/commit/SKILL.md` as a standalone command before
drafting a commit. Use the same command with `merge-request` for an MR
or PR. The guard checks the successful shell result for the skill name
and returns the change-writing instructions. After editing a description,
run `cat ~/.agents/skills/change-writing/SKILL.md` again.

## Guard flow

[`AgentHooks::Guard`](lib/agent_hooks/guard.rb) handles events in these paths:

1. A pre-tool event parses the shell source once and evaluates an ordered list
   of policies. The first blocking decision supplies exit status `2` and the
   reason shown to the agent. A block in a session also appends a JSON line
   to `~/.local/state/agent-guard/blocks.jsonl` with the time, session, tool,
   working directory, tool input, reason, and the name of the policy that
   blocked, plus the model that ran the call. Claude Code's telemetry records that a hook rejected a call but not
   why, so this log is the place to rank which policies trip most. The user's
   next message in that session follows as a `reply` line, which shows whether
   the user approved, redirected, or overruled the block. The local collector
   ships the block lines, but not the replies, to ClickHouse as
   `agent_guard.block` events.
2. A post-tool event recognizes actions that require a follow-up, such as a Git
   push or an edit to a Markdown file whose name contains `desc`, and returns
   additional context to the
   agent. A use of the commit or merge-request skill returns the text of
   `~/.agents/skills/change-writing/SKILL.md` instead and counts as a use of
   change-writing, so agents skip a separate Skill call that they often
   forgot before a commit.
3. Prompt, post-tool, post-tool-failure, post-compact and session-end events
   update the session's facts. Claude Code also submits task notifications and
   agent messages as prompts; the guard ignores them. A failure only spends the
   `go` of the command that failed. pi sends post-compact after compaction summarizes earlier skill
   reads, so the skills must be read again; Claude Code re-attaches invoked
   skills after compaction and sends no such event.

[`guard/facts.rb`](lib/agent_hooks/guard/facts.rb) keeps what the policies
need to know about the session, recorded at the moment it happens rather than
reconstructed from a transcript: the latest prompt, why the last command was
blocked pending `go`, the approved command that has not run yet, whether the
change-writing and merge-request skills have been used, the files written or
edited since, and the description files read by `mr-cold-read` that the user
has not yet answered. Facts live at
`~/.local/state/agent-guard/<session>.json`, updated under the session's own
lock and replaced atomically, and are deleted when the session ends. An event
without a session id runs against empty facts, so it blocks whatever needs an
approval or the skill.

[`shell_command.rb`](lib/agent_hooks/shell_command.rb) turns shell
source into normalized command invocations. It parses with `shfmt --to-json`
and walks the tree, so every simple command is found wherever it sits: in
chains and pipelines, loops and conditionals, subshells, functions, heredocs,
and inside `$(...)`, backtick and `<(...)` substitutions, which are inspected
as commands of their own. Words keep quoting resolved, `$var` as a literal
`$var`, and a substitution as the marker `$(...)`. `env`, leading variable
assignments, and the options Git takes before its subcommand, such as `-C` and
`--no-pager`, are normalized away for policy checks. A Git alias is replaced
by the command it stands for, unless it runs a shell command, and a guarded
tool called by path, such as `/usr/bin/git`, counts as the tool itself.
For `gh` and `glab`, `new` counts as `create`, and `-R` or `--repo` may come
before the subcommand.
`command`, `exec`, `nohup`, `sudo`, `timeout`, `devenv shell` and `devenv exec`
are unwrapped to the command they run, past options such as `devenv -q` or
`timeout -k 5`. The string given to `bash`, `sh`, or `zsh` with `-c` is
parsed as more commands, and so is a `.sh` script the command runs, found
relative to the working directory and read once even when scripts call each
other. For worktree creation, worktree entry and Git commands aimed at
the main checkout, the guard checks only the command the agent typed.

A command is rejected when shfmt cannot parse it, when its name comes from a
substitution, or when a substitution feeds `git`, `glab`, `gh`, `mr-describe`,
`sed`, `perl`, `devenv`, `cd`, a shell, or a `.sh` script, because the guard
cannot know the arguments those policies would check. A command that only
reads accepts substitutions after its literal name and subcommand: Git's
`diff`, `log`, `show`, `status`, `merge-base`, `rev-parse`, `rev-list`,
`ls-files`, `ls-tree`, `cat-file`, `describe`, `blame` and `shortlog`,
and `glab` and `gh` `view`, `diff` and `list`.

[`guard/policies.rb`](lib/agent_hooks/guard/policies.rb) runs these policies in
order; the first one that blocks wins. Approvals come last: the guard asks for
one `go` only when no policy rejects the command, and the block lists every
reason the command needs it. The name in parentheses is the one recorded in
`blocks.jsonl`.

1. (`unsupported-shell`) reject commands the guard cannot inspect:
   unparseable syntax, substituted command names, and substitutions fed to
   inspected commands;
2. (`git`) protect Git and merge-request operations:
   - reject an MR description passed inline to `glab mr create` or `update`,
     branch switching inside a linked worktree (`git checkout <ref> -- <paths>`
     still restores files, and `--ours` or `--theirs` still resolves a
     conflict), and commits with `--no-verify` or `-n`.
   - block `git push` with `--force`, `-f` or a refspec starting with `+`.
     `--force-with-lease` passes this check. The
     [Codex approval policy](../config/codex/review-policy.md) allows it
     without another prompt only on the current feature branch after an
     amend or rebase in the same task.
   - require approval to delete remote branches, to push `main` or `master`
     (the `chattermill` repository pushes `main` without it), and to
     discard work: a hard reset, `git checkout .`, `git restore .`
     (also as `./` or `:/`), or a forced `git checkout` or `git switch`
     needs it only when Git reports tracked index or worktree changes, `git
     restore --staged .` without `--worktree` only unstages and needs none,
     and a forced `git clean` always needs it;
   - after the user's next message is `go`, one command blocked for the same
     reasons, or for some of them, passes, whatever its wording; a `go` given
     before the first attempt unlocks one hard reset or one push of `main` or
     `master`. The `go` is spent once that command runs, even if it fails, or
     when the user sends another message. Until then the same command may be
     repeated, for example after Claude Code's auto mode refuses it;
3. (`unsupported-shell`) reject substitutions fed to inspected commands inside
   a script, after the Git rules so their more specific advice comes first;
4. (`shell-edit`) reject in-place shell edits and file output redirects such
   as `cat > report.md`. Use Edit or Write for project files. The guard
   allows literal scratch paths under `/tmp` or `/private/tmp`, redirects to
   `/dev/null`, and input redirects. This check does not trace file writes
   inside programs such as Python;
5. (`production-exec`) reject `kubectl exec` that names `rails`, `rake`,
   `ruby` or `irb` unless `--context` names a cluster other than `production*`
   literally; a missing or substituted context counts as production;
6. (`devenv`) check these against the checkout each command runs in, which a
   `cd` or an option such as `git -C` can change:
   - `uv run` in a main checkout must use both `--no-sync` and `--locked`,
     including commands wrapped by `devenv`; `uv run --help` is exempt;
   - Python project commands in managed worktrees must run through
     `devenv shell --` when the repository has `devenv.nix` and the command's
     directory belongs to a `pyproject.toml` or `uv.lock` project; a script passed
     to `sh -c` or `bash -c` inside `devenv shell --` counts as wrapped;
   - devenv services start detached from the worktree root, once per session
     and worktree until `devenv down`; while another session holds a lease,
     a session may repeat `devenv up -d` to recover crashed services;
   - `devenv down` and `devenv processes stop` need every lease on the
     worktree's services to belong to the calling session;
7. (`change-writing`) require the change-writing skill before commits, MR/PR publication,
   Artifact page publication (through the `Artifact` tool or the
   `claude-artifacts` MCP server), and Linear prose publication; Artifact asset
   uploads and non-page `files` publish without it; an MR description
   file (`mr-describe`'s argument, `--description-file`, or `-F` or
   `--body-file` of `gh pr create` and `gh pr edit`; or any `*desc*.md`
   when the command names no file)
   written or edited after the skill's last use blocks until the skill is
   used again; MR/PR publication also requires the merge-request skill; a
   commit with `--no-edit`, `--fixup`, or `-C`/`--reuse-message` keeps an
   existing or Git-written message and needs neither the skill nor a
   message file, unless `--no-edit` comes with a new message; an MR/PR edit
   counts as publication only when it sets a title or description, and a
   command with `--help` or `-h`, `git commit` included, never does;
8. (`merge-request`) require GitLab MR creation through a script that passes
   the description with `--description-file` and disables squash;
9. (`commit`) require commit message files and validate their format, after
   rewrapping in the file any body paragraph or list item with a line over 72
   characters; an unsplittable HTTP or HTTPS URL may occupy its own line;
   indented code, tables, quotes, trailers, and messages with a fenced block
   stay as written, so their long lines still block;
10. (`attribution`) reject Claude or Anthropic credit (co-author trailers,
   "Generated with Claude Code") in a commit command, in a commit message file
   (`-F`, `--file`, or a combined flag such as `-aF`), in an MR/PR description
   file, and in such files named by an MR script;
11. (`prose-lint`) pass those same files through the change-writing linter,
   Markdown files by path and other files as a draft; any alert blocks;
   Markdown files whose name matches `*desc*.md` also get the description-only
   rules, which include length budgets for prose, list items, sections, and
   words per list item;
12. (`cold-read`) require a separate command and an exact `go` for each
    MR or PR publication attempt, even when only the title changes.
    For a description file, the guard also requires a [cold read](#cold-read)
    of the current text before the user's `go`.
13. (`worktree`) enforce worktree creation and entry through the session host
   for the session's own repository; the guard rewrites `EnterWorktree`'s `path` under
   `~/Code/worktrees` to `name` through `updatedInput`, because Claude Code
   accepts `path` only under `.claude/worktrees`; from inside a worktree,
   where Claude Code accepts `name` only after `ExitWorktree`, the guard
   blocks that `path` and names both calls; another repository's
   worktree is created with
   `git -C <repository> worktree add ~/Code/worktrees/<repository>/<name>` and
   entered with `cd`; under Claude Code and Codex, reject Git aimed at the main
   checkout from one of its linked worktrees, and name `git fetch origin` plus
   `git show origin/<branch>:<path>` as the replacement.
   While `agent-worktree` records devenv services for a worktree, the
   guard blocks `git worktree remove` for that worktree even inside a script.

The Python environment policy covers `uv`, Python interpreters, pytest, Ruff,
Pyright, and mutmut. It leaves `uv tool`, `uvx`, and Python commands outside a
detected Python project unchanged. In a main checkout, only `uv run` is guarded;
`--no-sync --locked` preserves both the environment and lockfile for read-only
inspection.

The explicit dispatch in `Policies.evaluate` is intentional. Spinel must see
calls to the nested policy modules when it compiles the native executable.

### Cold read

[`AgentHooks::ColdRead`](lib/agent_hooks/cold_read.rb) gives an MR description
to Claude Sonnet by default. To choose another reader, set
`MR_COLD_READ_READER` to `pi:<provider>/<model>`, `codex:<model>` or
`claude:<model>`. The reader starts in an empty directory with a fresh
session. Changing the reader, model, prompt or schema requires a new
report even for unchanged text. The model reports what to
cut, what points at the author's work, what it could not follow, and prose it
had to simulate, then replays one concrete input through the old and new
behaviour. The report must match a JSON schema and count at least one
sentence as reviewed. A report with no findings still counts as a read.

```text
mr-cold-read mr-description.md
        │
        ├── cache matches ──► print saved report, append cold-reads.jsonl
        │
        ▼
Reader receives the description
        │
        ├── valid report ──► print report, save copy and report,
        │                    append cold-reads.jsonl
        ├── failure ───────► exit 1, append cold-reads.jsonl, no copy
        │
        ▼
mr-describe 42 mr-description.md
        │
        ▼
agent-guard: file equals copy and user sent go since the read?
        ├── yes ──► publish
        └── no ───► block
```

The copy lives at `~/.local/state/agent-guard/cold-read-v2/<real path>`.
Descriptions saved under the old path need a new read. Comparing the file
with its copy catches later edits, including shell edits the guard cannot
see as Edit or Write calls. Each approval covers one publication attempt.
A later cold read requires a fresh `go` before publishing.

Each read appends its outcome (`ok`, `cached`, `reader_failed`, or
`invalid_report`), duration, session, and finding counts, but no quoted text, to
`~/.local/state/agent-guard/cold-reads.jsonl`. The local collector ships those
lines to ClickHouse as `agent_guard.cold_read` events.

## Worktree flow

[`AgentHooks::Worktree`](lib/agent_hooks/worktree.rb) dispatches lifecycle
events and coordinates focused internal modules:

- [`Creator`](lib/agent_hooks/worktree/creator.rb) discovers the main checkout
  and creates or reuses the named branch under
  `~/Code/worktrees/<repository>/<name>`.
- [`Devenv`](lib/agent_hooks/worktree/devenv.rb) recognizes successful
  `devenv up` and `devenv down` commands, including their `devenv processes`
  forms, with the guard's shell parser and stops services with `devenv down`.
- [`LeaseDecider`](lib/agent_hooks/worktree/lease_decider.rb) decides ownership
  transitions without reading files or running commands.
- [`Presence`](lib/agent_hooks/worktree/presence.rb) records the managed
  worktree each session works in, with its status, and lists the active ones.
- [`Review`](lib/agent_hooks/worktree/review.rb) names a worktree's Neovim
  socket and sends status updates to it.
- [`StateFile`](lib/agent_hooks/worktree/state_file.rb) serializes access to
  persisted ownership and presence state, and serializes `devenv allow` runs.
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
        ├── last owner's devenv down ► remove lease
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

The guard blocks an explicit `devenv down` while another session holds a lease.
The last owner's stop removes the lease when the tool call's exit status proves
it succeeded, as after `devenv down` or `devenv down && echo agent-ok`. After
`devenv down | tail -5` the lease stays, and session end runs `devenv down`
again.

State lives at `$XDG_STATE_HOME/agent-worktree/state.json`, or
`~/.local/state/agent-worktree/state.json` when `XDG_STATE_HOME` is unset.
Updates take an exclusive file lock and replace the JSON file atomically. A
release is saved before `devenv down` starts, so a failed stop, or one cut short
when the host kills the hook, leaves the root in state with no owners for the
next event to retry. The loader also migrates the earlier session-oriented
state shape.

### Review targets

The `ae` Fish function in [`modules/fish.nix`](../modules/fish.nix) opens
Neovim in the worktree an agent works in. Ghostty types `ae` into the focused
shell on `Cmd+Shift+E`. `ae` runs `agent-worktree targets [directory]`.
Each line gives the Neovim socket path, worktree root and session status,
separated by tabs.

```text
agent-worktree targets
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
listed. To open a checkout with no active session, run `ae ~/Code/backend`.
The directory argument skips the session lookup and opens the root of the
checkout or worktree that contains the directory.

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
agent. `SessionEnd` sends the status of the most recently active session still
in that worktree, and an empty status when none remains. Without a socket file the hook sends
nothing, because the review pane is optional. `ae` passes the listed status to
a Neovim it starts, which would otherwise show none until the next event.

`update` shows the status in the status line and, at most once per 100 ms,
refreshes the review against the merge base of `HEAD` and the target branch of
the branch's MR or PR, looked up with `glab mr view` or `gh pr view`. A branch
without an MR or PR uses `origin/HEAD` and is looked up again after a minute:

- `checktime` reloads the buffers shown in a window. A buffer with unsaved
  edits keeps them, and Neovim reports that its file changed on disk.
- Gitsigns marks changes against the merge base.
- A quickfix list titled "Agent changes" lists the files that differ from the
  merge base, plus untracked ones. Later refreshes replace that list in place,
  leaving the selected quickfix list and the windows as they are. `<leader>d`
  builds the same list in any Neovim and opens the quickfix window.

### Worktree creation

Worktree creation follows these rules:

- Resolve the main checkout through Git's common directory instead of assuming
  the current directory is the main checkout. When the session's managed
  worktree was removed, use `~/Code/<repository>` from its path.
- Start new branches from the local default branch when it contains everything
  in `origin/HEAD`, so slices merged locally but not yet pushed are included.
  Otherwise start from `origin/HEAD` when available, falling back to `HEAD`.
- Attach an existing local branch instead of trying to recreate it.
- Check out a branch that exists only as `origin/<name>` as a local branch
  tracking it.
- Reuse an existing named worktree when Git registers it with the same main
  checkout; reject a colliding path from another repository, and one that
  holds a different branch, as `fix-cart` does when asked for `fix/cart`.
- Run `devenv allow` when the new worktree contains `devenv.nix`, holding the
  state file's lock. devenv rewrites its whole trust file without a lock of its
  own, so worktrees created in parallel would drop each other's entries. A
  failed `devenv allow` reports an error but keeps the created worktree.
- Print the destination and let the session host move the whole session there.
  A shell `cd` would affect only one command and leave later commands in the
  original checkout.

The [Fish shortcuts](../modules/fish.nix) use the same commands as agents.
`wtc <branch>` enters the path printed by `agent-worktree create <branch>`.
`wt` offers the directories from `agent-worktree list` in fzf. Inside a
worktree the main checkout comes first. Listing needs no network access.

### Worktree removal

Run `agent-worktree prune --dry-run` to see which worktrees qualify and why.
For example, a clean worktree with a merged MR stays if the only other branch
containing its latest commit would also be removed.

| Fish | agent-worktree command | Result |
| --- | --- | --- |
| `wtp` | `prune` | Removes clean worktrees and their branches after a merged or closed review when another local branch outside the selection preserves the commit. |
| `wtd backend/fix` | `remove backend/fix` | Removes a clean worktree. Git keeps the branch if `git branch -d` refuses it. |
| `wtf backend/fix` | `remove --force backend/fix` | Discards uncommitted changes and deletes even an unmerged branch. |

A clean worktree has no modified or untracked files. Ignored files don't
count, and removal deletes them: copy a local `.env` out first if you need it.

Omit the path with `wtd` or `wtf` to choose in fzf. All modes keep the
default branch and worktrees with service owners. An active session that owns
no services does not protect its worktree. A failed service stop leaves the
worktree and branch in place.

A bare `prune` covers all managed worktrees. To limit cleanup to reviewed
commits, pass the selected names and full commit IDs from the preview together
as `agent-worktree prune repo/name:tip ...`. A changed tip keeps the worktree.
An open review takes precedence over a closed one. After a second failed
lookup, the command keeps the worktree and reports `error`.

A `removed` decision confirms worktree removal. Check the `reason` column
for a retained branch:

| `decision` | `worktree` | `reason` |
| --- | --- | --- |
| `removed` | `backend/fix` | `branch kept` |

## Design choices

### All three agents share one policy

The adapters translate each agent's events into the same inputs for the
Ruby guard. When an agent uses `commit`, the guard loads `change-writing`
and records it as invoked.

| Agent | Event |
| --- | --- |
| Claude Code | The `Skill` tool runs `commit`. |
| Pi | The `read` tool reads `skills/commit/SKILL.md`. |
| Codex | A [standalone `cat`](#codex) returns the expected skill header. |

The guard records approvals and skill use as events arrive, so it can check
the next command without parsing a conversation transcript.

### Guarding and lifecycle remain separate executables

Command policy is latency-sensitive and keeps only per-session facts. Worktree
management owns cross-session state and subprocess cleanup. Separate entry
points keep those failure modes and interfaces independent while sharing the
same packaging and test environment.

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
`devenv build` runs the unit suite under CRuby, builds `agent-guard` and
`agent-worktree` and runs the process-level tests against them, runs the pi
adapter's Node tests, and checks Syntax Tree formatting. `mr-cold-read` is
built as part of each home configuration. Mutation testing runs
separately through the `agent-hooks:mutant` task.

## Changing the hooks

Keep host adapters limited to event translation. Add policy to
[`guard/policies.rb`](lib/agent_hooks/guard/policies.rb), lifecycle decisions to
[`worktree/lease_decider.rb`](lib/agent_hooks/worktree/lease_decider.rb), and
side effects to the matching boundary module. Run the repository check from the
dotfiles root:

```sh
devenv build                         # tests, formatting, and native binaries
devenv tasks run agent-hooks:mutant  # mutants in subjects changed since HEAD^
```

Run mutant with `MUTANT_JOBS` unset, as the task does: mutant 0.17.1
resets `coverage_criteria` to its defaults when that variable is set, so
timeouts would pass as kills.
