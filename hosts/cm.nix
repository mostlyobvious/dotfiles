{ inputs }:

{
  arch = "aarch64-darwin";

  system = {
    imports = [
      ../modules/profiles/darwin-system.nix
      inputs.chattermill.darwinModules.default
    ];

    homebrew.casks = [
      "ghostty"
      "monitorcontrol"
      "bambu-studio"
      "google-chrome"
      "slack"
      "signal"
      "claude"
      "1password"
      "1password-cli"
    ];
  };

  users = {
    mostlyobvious = {
      admin = true;
      modules = [
        ../modules/profiles/darwin-home.nix
        ../modules/clickhouse.nix
        ../modules/claude-telemetry.nix
        ../modules/safari-reading-list.nix
        inputs.chattermill.homeModules.default
      ];
    };
  };
}
