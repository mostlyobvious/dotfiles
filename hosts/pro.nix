{
  system = {
    imports = [
      ../modules/profiles/darwin-system.nix
      (
        { pkgs, ... }:
        {
          environment.systemPackages = [
            (pkgs.writeShellApplication {
              name = "codex";
              text = ''
                exec /Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex "$@"
              '';
            })
          ];
        }
      )
    ];

    homebrew = {
      casks = [
        "discord"
        "ghostty"
        "logseq"
        "onyx"
        "blender"
        "vectorcraft"
        "openscad@snapshot"
        "bambu-studio"
        "brave-browser"
        "slack"
        "signal"
        "syntax-highlight"
        "deckset"
        "claude"
        "chatgpt"
        "insta360-studio"
        "ia-presenter"
        "whatsapp"
      ];
      masApps = {
        "iA Writer" = 775737590;
        "Photomator" = 1444636541;
        "Amphetamine" = 937984704;
        "uBlock Origin Lite" = 6745342698;
      };
    };
  };

  users = {
    mostlyobvious = {
      admin = true;
      modules = [
        ../modules/profiles/darwin-home.nix
        ../modules/clickhouse.nix
        ../modules/agent-telemetry.nix
        (
          { pkgs, ... }:
          let
            vectorcraftCli = pkgs.writeShellApplication {
              name = "vectorcraft-cli";
              text = ''
                exec /Applications/VectorCraft.app/Contents/MacOS/vectorcraft-cli "$@"
              '';
            };
          in
          {
            home.packages = [
              pkgs.llama-cpp
              vectorcraftCli
            ];
          }
        )
        {
          home.file.".pi/agent/models.json".text = builtins.toJSON {
            providers.local-vision = {
              baseUrl = "http://127.0.0.1:9931/v1";
              api = "openai-completions";
              apiKey = "local";
              models = [
                {
                  id = "Qwen/Qwen3-VL-8B-Instruct-GGUF:Q4_K_M";
                  input = [
                    "text"
                    "image"
                  ];
                  contextWindow = 8192;
                  maxTokens = 2048;
                }
              ];
            };
          };

          targets.darwin.defaults."org.sbarex.SourceCodeSyntaxHighlight" = {
            about = false;
            "uti-settings"."dyn.ah62d4rv4ge81k55rru".syntax = "toml";
          };
        }
        ../modules/history.nix # iCloud-backed; this account only
      ];
    };
  };
}
