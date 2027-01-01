# dotfiles

Nix-managed: nix-darwin for macOS system state and home-manager for every
account. `devenv.nix` owns machine orchestration, `devenv.yaml` declares the
inputs, and `devenv.lock` pins them.

## Layout

- `hosts/`: the root of the tree, with one file per machine containing
  its system modules, Homebrew casks, and accounts.
- `lib/`: builds each host's system and homes for the devenv outputs.
- `modules/`: nix-darwin and home-manager modules selected by each host
  and account in `hosts/`; `modules/profiles/` groups the ones every Mac
  gets.
- `config/`: raw dotfiles delivered by the modules.
- [`skills/`](#shared-skills): agent skills shared by Claude Code, Pi and Codex.
- [`agent-hooks/`](agent-hooks/README.md) and `packages/`: the Ruby source
  and Nix packages for the `agent-guard` and `agent-worktree` hooks and
  the `mr-cold-read` command.
- `evals/`: synthetic cases and scripts that measure how agent skills perform.

Outputs mirror the tree: `outputs.<host>.system` and
`outputs.<host>.homes.<user>`. `devenv build` builds each of them along with
`outputs.checks`: nixfmt, deadnix, the agent-hooks tests, the Codex reviewer check, the
`change-writing` Vale checks, and a check that keeps private material out of
the merge-request writing evals.

## Apply

Before running `rebuild` on a Mac with Homebrew, check the package lists for
that host. Homebrew runs with `cleanup = "zap"` and removes undeclared packages
and apps, including app data that a cask's zap rules name.

```sh
rebuild                              # apply this host
devenv build                         # build every host and run the checks
devenv tasks run skills:check        # verify links from the main checkout
devenv tasks run agent-hooks:mutant  # mutation-test code changed since HEAD^
```

`rebuild` comes from the devenv shell, which Fish enters with the directory.
It derives the host from `scutil --get LocalHostName` and converges
everything in order: the nix-darwin system, then each account's home (the
invoking user directly, other accounts via `sudo -u`).

## Shared skills

[Home Manager](modules/skills.nix) links each skill directory back to
`skills/` in the main checkout. Claude Code reads `~/.claude/skills/`.
Pi and Codex read `~/.agents/skills/`. Edits to an existing skill need
only a local merge. Run `rebuild` after adding, renaming or removing a
skill directory.

An agent can select [`review-rounds`](skills/review-rounds/SKILL.md) for a
general code review. [`review-prose`](skills/review-prose/SKILL.md) runs only
on request. [Skill mechanics](skills/writing-for-agents/SKILL-MECHANICS.md)
shows how to set up either behaviour.

| Stage of `review-rounds` | Skills | Scope |
| --- | --- | --- |
| Design | `codebase-design` | All reviews |
| Code and tests | `review-correctness` and `test-design` | All reviews |
| Commit series | `review-commits` | [Branches, PRs and MRs](skills/review-rounds/BRANCH.md) |

Claude Code reads the workflows through `~/.claude/workflows/`.
In the first two rounds, [`review-find`](workflows/review-find.js) verifies
findings and [`review-fix`](workflows/review-fix.js) applies the fixes you
choose. Without those workflows, the agent follows the
[same rounds](skills/review-rounds/ROUNDS.md) in the current session.

## Codex

On `pro`, `rebuild` installs ChatGPT and puts the app’s bundled `codex`
command on `PATH`. On other hosts, install Codex separately.

`rebuild` writes `~/.codex/AGENTS.md` and adds guard and worktree hooks to
`~/.codex/hooks.json` alongside existing hooks. After rebuilding, open
`/hooks` in Codex and review the entries that run `agent-guard --codex`
or `agent-worktree --codex`.
Codex skips untrusted hooks.

Run `agent-worktree create fix/search` from a repository checkout to
create or reuse the branch. Use the printed path as the working directory.
With the hooks trusted, Codex shares worktree tracking with Claude Code
and pi. The last session that started devenv in a managed worktree stops
it on exit. If the hooks are inactive, check for other sessions before
running `devenv down` yourself.

Each `rebuild` [updates `~/.codex/config.toml`](config/codex/configure.py).
It sets `features.omit_skill_descriptions` to `false` so Codex can match
requests against skill descriptions. It also sets the status line and
telemetry exporters.

`rebuild` sets `approvals_reviewer` to `auto_review` and removes the
redundant `on-request` approval setting. It replaces `auto_review.policy`
with the [pinned OpenAI policy](packages/codex-reviewer.nix) followed by
[the Git and publishing rules](config/codex/review-policy.md). Other
settings and hooks stay in place. The reviewer sees only actions that
require approval. Managed policy takes precedence.

Review the project Stop hook in `/hooks` too. Claude Code, Pi and Codex
run `config/check-project` at the end of a turn in a trusted checkout.
A failed build asks the agent for one more turn.

In a trusted checkout, `codex mcp get devenv` and `pi mcp list` show the
project server from `.codex/config.toml` and `.pi/mcp.json` respectively.
Pi's project entry takes precedence over a disabled user entry.

## Bootstrap fresh Mac

Install the Xcode Command Line Tools with `xcode-select --install`, clone this
repository, and run from its root:

```sh
curl -fsSL https://install.determinate.systems/nix | sh -s -- install --determinate
/nix/var/nix/profiles/default/bin/nix run nixpkgs#devenv -- shell -- rebuild <host>
```

`<host>` is one of `hosts/`. The private inputs need an SSH key that can read
them. `rebuild` installs Homebrew and devenv. Afterwards open a new terminal
and run `devenv allow` here, so Fish enters the shell from then on.

## Design

### Determinate owns Nix

The Determinate installer manages the daemon and `/etc/nix/nix.conf`;
nix-darwin runs with `nix.enable = false` so the two never fight. Extra
daemon settings go through `determinateNix.customSettings`, which lands in
`nix.custom.conf`.

### The dotfiles own switching

`hosts/cm.nix` keeps the work machine in the same host tree and imports the
private Chattermill Home Manager and Darwin modules for work requirements.
The `chattermill` repository remains a separate pinned input. Evaluating
or switching the `cm` configuration requires SSH access to that repository.

### Unstable everywhere

All outputs use `nixos-unstable`. `home-manager` and `nix-darwin` follow
the root nixpkgs, so shared modules evaluate against the same packages on
every host and in the development shell. `devenv.lock` provides determinism;
`devenv update` performs deliberate upgrades.

### Dotfile delivery defaults to the Nix store

Config lives inline in `modules/` as program options or Nix strings. The
Nix store delivers read-only files that match the checkout and can
be rolled back. `config/` holds only exceptions where an application owns
the file, rewrites it through its UI, or needs a live edit loop, such as
Neovim and agent settings.

### Neovim plugins stay in vim.pack

`vim.pack` + `nvim-pack-lock.json` already pin plugins and work anywhere
with git + neovim. Nix's job for nvim is the binary and the config tree.

### Ruby uses per-project development environments

Projects declare Ruby in their own `devenv.nix`, which devenv's Fish hook
loads on entry; these dotfiles install no global Ruby. `modules/ruby.nix` holds
only gem and IRB settings.

### Homebrew manages GUI applications

Casks, MAS apps, and host-only formulae are declared per host in `hosts/`;
Nix provides the remaining CLI tooling. ArtCraft installs its desktop apps
as casks and its agent-facing CLIs as formulae. Automatic updates and upgrades
remain disabled to keep switching fast. nix-darwin manages an existing
Homebrew installation; `rebuild` installs Homebrew when absent.

Apple's `container` CLI is installed from its signed package, not the
Homebrew formula. The formula's binaries are ad hoc signed; the signed
package places the CLI at `/usr/local/bin/container`. `rebuild`
installs the pinned 1.6.0 package when the CLI is missing or a different
version is installed, stopping any running container services first. The
package requires macOS 26 or later. Each account's launch agent starts
the container service from the package path at login. See
[Apple's releases](https://github.com/apple/container/releases).

### Agent telemetry stays local

On both hosts, Claude Code and Codex send logs, metrics and traces to the local
OpenTelemetry collector. Pi exports turn and tool spans and token counts.
Filter by the `agent.harness` resource attribute to compare agents.
`modules/agent-telemetry.nix` runs the collector as a launch agent.
The collector keeps data in the local ClickHouse `otel` database for 30 days.
It reads two guard logs from `~/.local/state/agent-guard/` and stores them
as `agent_guard.block` and `agent_guard.cold_read` events. The collector
filters user replies out of `blocks.jsonl` before export.

### Theme

Nightfox (Duskfox dark, Dawnfox light) across terminals, editors, CLI
tools, and agent UI. Match new tool config to
<https://github.com/EdenEast/nightfox.nvim> when it supports theming.
