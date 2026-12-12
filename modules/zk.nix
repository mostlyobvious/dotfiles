{ config, lib, ... }:

let
  journalDir = "${config.home.homeDirectory}/Documents/Journal";
in
{
  programs.zk = {
    enable = true;
    settings = {
      notebook.dir = journalDir;
      note = {
        filename = "{{format-date now '%Y-%m-%d'}}";
        template = "daily.md";
      };
      alias = {
        today = "zk new";
        days = "zk edit --interactive --sort path- $argv";
        search = "zk edit --interactive --sort path- --match \"$argv\"";
      };
    };
  };

  xdg.configFile."zk/templates/daily.md".text = ''
    # {{format-date now '%A, %Y-%m-%d'}}

    - [ ]
  '';

  home.activation.zkJournal = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p ${lib.escapeShellArg "${journalDir}/.zk"}
  '';
}
