{ config, lib, ... }:

{
  homebrew = {
    enable = true;
    enableFishIntegration = false; # inlined statically in modules/fish.nix

    global.autoUpdate = false;

    onActivation = {
      # Removes undeclared casks with their data, but never App Store apps.
      cleanup = "zap";
      autoUpdate = false;
      upgrade = false;

    };

    # mas cannot sign in or purchase; the Apple ID must already own the apps.
    brews = lib.optional (config.homebrew.masApps != { }) "mas";
  };
}
