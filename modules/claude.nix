{
  config,
  lib,
  pkgs,
  ...
}:

let
  # writeShellApplication shellchecks both scripts at build time and pins jq.
  statusline = pkgs.writeShellApplication {
    name = "statusline-command";
    runtimeInputs = [ pkgs.jq ];
    text = builtins.readFile ./claude/statusline-command.sh;
  };
  mrDescribe = pkgs.writeShellApplication {
    name = "mr-describe";
    runtimeInputs = [
      pkgs.diffutils
      pkgs.glab
      pkgs.jq
    ];
    text = builtins.readFile ./claude/mr-describe.sh;
  };
  mrColdRead = pkgs.callPackage ../packages/mr-cold-read.nix {
    claude = config.programs.claude-code.package;
  };
  worktreeMrs = pkgs.writeShellApplication {
    name = "worktree-mrs";
    runtimeInputs = [
      pkgs.findutils
      pkgs.gh
      pkgs.git
      pkgs.glab
      pkgs.jq
    ];
    text = builtins.readFile ./claude/worktree-mrs.sh;
  };
  agentGuard = pkgs.callPackage ../packages/agent-guard.nix { };
  agentWorktree = pkgs.callPackage ../packages/agent-worktree.nix { };
in
{
  imports = [ ./agents.nix ];

  programs.claude-code = {
    enable = true;
    package = pkgs.llm-agents.claude-code;
    mutableSettings = true;
    settings = builtins.fromJSON (builtins.readFile ../config/claude/settings.json);
  };

  # Static scripts referenced by settings.json under stable ~/.claude paths.
  home.file.".claude/statusline-command.sh".source = lib.getExe statusline;
  home.file.".claude/hooks/agent-guard".source = lib.getExe agentGuard;
  home.file.".claude/hooks/agent-worktree".source = lib.getExe agentWorktree;
  # Claude Code loads plugins found under ~/.claude/skills as <name>@skills-dir.
  home.file.".claude/skills/statusline".source =
    config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/config/claude/plugins/statusline";

  home.packages = [
    mrDescribe
    mrColdRead
    worktreeMrs
  ];
}
