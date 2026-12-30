{ config, lib, ... }:

{
  homebrew = {
    enable = true;

    global.autoUpdate = false;

    # Removes undeclared casks with their data, but never App Store apps.
    onActivation.cleanup = "zap";

    # mas cannot sign in or purchase; the Apple ID must already own the apps.
    brews = lib.optional (config.homebrew.masApps != { }) "mas";
  };
}
