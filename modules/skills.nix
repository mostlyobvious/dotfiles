{ ... }:

{
  programs.agent-skills = {
    enable = true;

    sources.local = {
      path = ../skills;
      filter.maxDepth = 1;
    };

    skills.enableAll = [ "local" ];

    targets.claude.enable = true;
    targets.pi.enable = true;
  };
}
