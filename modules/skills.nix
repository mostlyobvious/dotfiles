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
