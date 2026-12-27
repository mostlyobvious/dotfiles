{
  username,
  hostname,
  ...
}:

{
  nixpkgs.hostPlatform = "aarch64-darwin";

  networking.computerName = hostname;
  networking.hostName = hostname;
  networking.localHostName = hostname;

  # Determinate owns the Nix daemon and /etc/nix/nix.conf.
  nix.enable = false;

  # devenv needs a trusted user; trust amounts to root on the store, so not @admin.
  determinateNix.customSettings.trusted-users = [ username ];

  system.primaryUser = username;
  system.stateVersion = 7;

  users.users.${username} = {
    name = username;
    home = "/Users/${username}";
  };
}
