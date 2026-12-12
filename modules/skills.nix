{ config, ... }:

let
  skills = config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/skills";
in
{
  home.file.".claude/skills".source = skills;
  home.file.".pi/agent/skills".source = skills;
  home.file.".claude/workflows".source =
    config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/workflows";
}
