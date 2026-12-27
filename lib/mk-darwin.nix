{ inputs, pkgs }:

# Builds one host's nix-darwin system from its tree entry (system module,
# users map). Every account's home is standalone (see mk-home.nix);
# this only wires the OS-level system + account provisioning.
hostName: host:
let
  inherit (pkgs) lib;

  admins = lib.filterAttrs (_: u: u.admin or false) host.users;
  adminNames = builtins.attrNames admins;

  # system.primaryUser is the sole admin automatically; a multi-admin host
  # must mark exactly one account primary = true.
  primaryUser =
    if adminNames == [ ] then
      throw "host ${hostName} has no admin account"
    else if builtins.length adminNames == 1 then
      builtins.head adminNames
    else
      let
        primaries = builtins.filter (name: admins.${name}.primary or false) adminNames;
      in
      assert lib.assertMsg (
        builtins.length primaries == 1
      ) "host ${hostName}: multi-admin hosts must mark exactly one account primary = true";
      builtins.head primaries;

in
inputs.nix-darwin.lib.darwinSystem {
  specialArgs = {
    username = primaryUser;
    hostname = hostName;
    allAccounts = builtins.attrNames host.users;
  };
  modules = [
    inputs.determinate.darwinModules.default
    { nixpkgs.pkgs = pkgs; }
    host.system
  ];
}
