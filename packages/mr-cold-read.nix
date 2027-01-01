{
  lib,
  callPackage,
  claude,
}:

let
  mkSpinelApplication = callPackage ./mk-spinel-application.nix { };
in
mkSpinelApplication {
  name = "mr-cold-read";
  sources = [ ../agent-hooks/lib/agent_hooks/cold_read.rb ];

  postPatch = ''
    substituteInPlace lib/agent_hooks/cold_read.rb \
      --replace-fail 'CLAUDE = "claude"' 'CLAUDE = "${lib.getExe claude}"'
  '';
}
