{ config, lib, ... }:

let
  skillsDir = "${config.my.dotfilesDir}/skills";
  skillNames = builtins.attrNames (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../skills)
  );
in
{
  home.file =
    lib.genAttrs' skillNames (
      name:
      lib.nameValuePair ".claude/skills/${name}" {
        source = config.lib.file.mkOutOfStoreSymlink "${skillsDir}/${name}";
      }
    )
    // {
      ".pi/agent/skills".source = config.lib.file.mkOutOfStoreSymlink skillsDir;
      ".claude/workflows".source =
        config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/workflows";
    };
}
