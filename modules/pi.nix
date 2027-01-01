{
  config,
  lib,
  pkgs,
  ...
}:

{
  programs.pi-coding-agent = {
    enable = true;
    package =
      if config.launchd.agents ? otel-collector then
        pkgs.symlinkJoin {
          name = "pi-local-telemetry";
          paths = [ pkgs.llm-agents.pi ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postBuild = ''
            wrapProgram "$out/bin/pi" --set-default PI_LOCAL_OTEL 1
          '';
          inherit (pkgs.llm-agents.pi) version meta;
        }
      else
        pkgs.llm-agents.pi;
    mutableSettings = true;
    extraPackages = [ pkgs.nodejs ];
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
      theme = "dawnfox/duskfox";
      quietStartup = true;
    };
  };

  home.activation.cleanPiDiscovery = lib.hm.dag.entryAfter [ "piCodingAgentMutableSettings" ] (
    lib.hm.generators.mkImpureConfigMerger {
      inherit pkgs;
      format = "json";
      empty = "{}";
      mode = "600";
      path = "${config.programs.pi-coding-agent.configDir}/settings.json";
      staticSettings = pkgs.writeText "empty-pi-settings.json" "{}";
      jqOperation = ''
        $dynamic
        | if .extensions == ["extensions"] then del(.extensions) else . end
        | if .skills then
            .skills |= map(select(type != "string" or
              (startswith("/nix/store/") and endswith("/.pi/skills/impeccable") | not)))
            | if .skills == [] then del(.skills) else . end
          else . end
      '';
    }
  );

  home.sessionVariables.PI_SKIP_VERSION_CHECK = "1";

  # The agent-guard extension already runs the hooks in ~/.claude/settings.json.
  home.file.".pi/agent/claude-hooks.json".text = builtins.toJSON {
    loadUserSettings = false;
    startupSummary = "off";
  };

  home.file.".pi/agent/extensions".source =
    config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/config/pi/extensions";
}
