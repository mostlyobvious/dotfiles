{ inputs, pkgs }:

# Standalone home-manager. `modules` is one account's flat module list —
# everything it gets, including its own identity module.
{ user, modules }:
inputs.home-manager.lib.homeManagerConfiguration {
  pkgs = pkgs.extend inputs.llm-agents.overlays.shared-nixpkgs;
  extraSpecialArgs = {
    username = user;
    inherit inputs;
  };
  inherit modules;
}
