{ pkgs, ... }:

let
  readingList = pkgs.writeShellApplication {
    name = "reading-list";
    runtimeInputs = [
      pkgs.fzf
      pkgs.python315
    ];
    text = ''
      exec python3 ${./safari-reading-list.py} "$@"
    '';
  };
in
{
  home.packages = [ readingList ];
}
