{
  config,
  lib,
  pkgs,
  ...
}:

let
  impeccable = pkgs.callPackage ../packages/impeccable.nix { };
  skillsDir = "${config.my.dotfilesDir}/skills";
  skillNames = builtins.attrNames (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../skills)
  );
  links =
    directory:
    lib.genAttrs' skillNames (
      name:
      lib.nameValuePair "${directory}/${name}" {
        source = config.lib.file.mkOutOfStoreSymlink "${skillsDir}/${name}";
      }
    );
in
{
  home.activation.migratePiSkills =
    lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
      ''
        piSkills="$HOME/.pi/agent/skills"
        if [[ -L "$piSkills" && $(readlink "$piSkills") == /nix/store/*-home-manager-files/.pi/agent/skills ]]; then
          run unlink "$piSkills"
          misplaced=${lib.escapeShellArg "${skillsDir}/impeccable"}
          if [[ -L "$misplaced" && $(readlink "$misplaced") == /nix/store/*-home-manager-files/.pi/agent/skills/impeccable ]]; then
            run mkdir -p "$piSkills"
            run mv -nT "$misplaced" "$piSkills/impeccable"
          fi
        fi
      '';

  home.file =
    links ".claude/skills"
    // links ".agents/skills"
    // {
      ".codex/skills/impeccable".source = "${impeccable}/codex";
      ".claude/skills/impeccable".source = "${impeccable}/claude";
      ".pi/agent/skills/impeccable".source = "${impeccable}/pi";
      ".claude/workflows".source =
        config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/workflows";
    };
}
