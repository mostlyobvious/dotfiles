{ config, pkgs, ... }:

let
  agentGuard = pkgs.callPackage ../packages/agent-guard.nix { };
  agentWorktree = pkgs.callPackage ../packages/agent-worktree.nix { };
in
{
  imports = [ ./agents.nix ];

  programs.pi-coding-agent = {
    enable = true;
    package = pkgs.llm-agents.pi;
    mutableSettings = true;
    extraPackages = [
      agentGuard
      agentWorktree
      pkgs.nodejs
    ];
    settings = {
      collapseChangelog = true;
      defaultProvider = "openai-codex";
      defaultModel = "gpt-6.2-sol";
      defaultTools = [ "+codemode" ];
      packages = [
        "npm:@juancrg90/nightfox-themes"
        "npm:@jordyvanvorselen/pi-claude-hooks@0.1.2"
        "git:github.com/code-yeongyu/pi-lsp-client@v0.2.0"
      ];
      extensions = [ "extensions" ];
      theme = "dawnfox/duskfox";
      quietStartup = true;
    };
  };

  home.sessionVariables.PI_SKIP_VERSION_CHECK = "1";

  # The agent-guard extension already runs the hooks in ~/.claude/settings.json.
  home.file.".pi/agent/claude-hooks.json".text = builtins.toJSON {
    loadUserSettings = false;
    startupSummary = "off";
  };

  home.file.".pi/agent/extensions".source =
    config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/config/pi/extensions";
}
