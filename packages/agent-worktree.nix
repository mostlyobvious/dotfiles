{ callPackage }:

let
  mkSpinelApplication = callPackage ./mk-spinel-application.nix { };
in
mkSpinelApplication {
  name = "agent-worktree";
  sources = [
    ../agent-hooks/lib/agent_hooks/codex.rb
    ../agent-hooks/lib/agent_hooks/shell_command.rb
    ../agent-hooks/lib/agent_hooks/git_repository.rb
    ../agent-hooks/lib/agent_hooks/worktree.rb
    ../agent-hooks/lib/agent_hooks/worktree
  ];
}
