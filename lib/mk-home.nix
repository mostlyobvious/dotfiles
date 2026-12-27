{ inputs, pkgs }:

{ user, modules }:
inputs.home-manager.lib.homeManagerConfiguration {
  pkgs = pkgs.extend inputs.llm-agents.overlays.shared-nixpkgs;
  extraSpecialArgs = {
    username = user;
    inherit inputs;
  };
  inherit modules;
}
