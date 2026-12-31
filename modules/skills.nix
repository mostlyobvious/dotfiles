{
  config,
  lib,
  pkgs,
  ...
}:

let
  impeccable = pkgs.fetchzip {
    url = "https://github.com/pbakaus/impeccable/releases/download/skill-v4.13.22/universal.zip";
    hash = "sha256-vVCyS3q6Fmry3K7q0ZOnsUIuugqAWTdkeibM7McGsEk=";
    stripRoot = false;
  };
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
  programs.pi-coding-agent.settings.skills = [ "${impeccable}/.pi/skills/impeccable" ];

  home.file =
    links ".claude/skills"
    // links ".agents/skills"
    // {
      ".agents/skills/impeccable".source = "${impeccable}/.codex/skills/impeccable";
      ".claude/skills/impeccable".source = "${impeccable}/.claude/skills/impeccable";
      ".pi/agent/skills".source = config.lib.file.mkOutOfStoreSymlink skillsDir;
      ".claude/workflows".source =
        config.lib.file.mkOutOfStoreSymlink "${config.my.dotfilesDir}/workflows";
    };
}
