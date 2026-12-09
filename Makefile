NIX = /nix/var/nix/profiles/default/bin/nix

.DEFAULT_GOAL := switch

bootstrap:
	@test -n "$(HOST)" || { echo "usage: make bootstrap HOST=<host>" >&2; exit 1; }
	@xcode-select -p > /dev/null 2>&1 || \
	  { xcode-select --install; \
	    echo "Command Line Tools installer started; re-run 'make bootstrap' once it finishes." >&2; \
	    exit 1; }
	@test -x $(NIX) || \
	  curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix \
	    | sh -s -- install --determinate --no-confirm
	$(NIX) run .#bootstrap -- $(HOST)

switch:
	$(NIX) run .#switch

check:
	$(NIX) flake check

mutant:
	cd agent-hooks && env -u MUTANT_JOBS mutant run --since master 'AgentHooks::Guard*' 'AgentHooks::Worktree*'

mutant-all:
	cd agent-hooks && env -u MUTANT_JOBS mutant run 'AgentHooks::Guard*' 'AgentHooks::Worktree*'

.PHONY: bootstrap switch check mutant mutant-all
