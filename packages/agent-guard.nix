{
  lib,
  callPackage,
  vale,
  writeShellApplication,
}:

let
  mkSpinelApplication = callPackage ./mk-spinel-application.nix { };
  lint = writeShellApplication {
    name = "change-writing-lint";
    runtimeInputs = [ vale ];
    text = ''exec ${../skills/change-writing}/scripts/lint "$@"'';
  };
in
mkSpinelApplication {
  name = "agent-guard";
  sources = [
    ../agent-hooks/lib/agent_hooks/cold_read.rb
    ../agent-hooks/lib/agent_hooks/guard.rb
    ../agent-hooks/lib/agent_hooks/git_repository.rb
    ../agent-hooks/lib/agent_hooks/worktree/path.rb
    ../agent-hooks/lib/agent_hooks/worktree/lease_decider.rb
    ../agent-hooks/lib/agent_hooks/worktree/state_file.rb
    ../agent-hooks/lib/agent_hooks/guard
    ../agent-hooks/lib/agent_hooks/codex.rb
    ../agent-hooks/lib/agent_hooks/shell_command.rb
  ];

  postPatch = ''
    substituteInPlace bin/agent-guard \
      --replace-fail 'lint: "change-writing-lint"' 'lint: "${lib.getExe lint}"'
  '';
}
