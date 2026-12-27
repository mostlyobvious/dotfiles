{
  arch = "aarch64-darwin";

  system = {
    imports = [
      ../modules/profiles/darwin-system.nix
    ];

    # Homebrew installs are machine-wide, so each host declares its own.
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
        "affinity"
        "deckset"
        "claude"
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

  # the invoking admin activates directly, every other account via sudo -u
  users = {
    mostlyobvious = {
      admin = true;
      modules = [
        ../modules/profiles/darwin-home.nix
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
            home.packages = [ vectorcraftCli ];
          }
        )
        {
          targets.darwin.defaults."org.sbarex.SourceCodeSyntaxHighlight" = {
            about = false;
            "uti-settings"."dyn.ah62d4rv4ge81k55rru".syntax = "toml";
          };
        }
        ../modules/history.nix # iCloud-backed; this account only
        ../modules/lima.nix
        {
          my.limaVms = [ "nixden" ]; # aliased in ssh config; declared in vms below
        }
      ];
    };
  };

  vms = {
    # nixden = import ../vms/nixden.nix;
  };
}
