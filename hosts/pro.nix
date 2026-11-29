{
  arch = "aarch64-darwin";

  system = {
    imports = [
      ../modules/profiles/darwin-system.nix
    ];

    # Homebrew installs are machine-wide, so casks/MAS apps are a host concern.
    homebrew = {
      casks = [
        "discord"
        "figma"
        "ghostty"
        "logseq"
        "onyx"
        "zed"
        "autodesk-fusion"
        "blender"
        "openscad@snapshot"
        "bambu-studio"
        "brave-browser"
        "slack"
        "signal"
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
        "ActionBar" = 6758538752;
        "AdGuard: Ad Blocker for Safari" = 1440147259;
      };
    };
  };

  # the invoking admin activates directly, every other account via sudo -u
  users = {
    mostlyobvious = {
      admin = true;
      modules = [
        ../modules/profiles/darwin-home.nix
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
