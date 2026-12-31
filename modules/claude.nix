{
  config,
  pkgs,
  ...
}:

let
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
in
{
  programs.claude-code = {
    enable = true;
    package = pkgs.llm-agents.claude-code;
    mutableSettings = true;
    settings = builtins.fromJSON (builtins.readFile ../config/claude/settings.json);
  };

  # Claude Code loads plugins found under ~/.claude/skills as <name>@skills-dir.
  home.file.".claude/skills/statusline".source =
    config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/config/claude/plugins/statusline";

  home.packages = [
    mrDescribe
    mrColdRead
    worktreeMrs
  ];
}
