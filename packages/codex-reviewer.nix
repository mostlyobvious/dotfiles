{ pkgs }:
let
  upstream = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/openai/codex/rust-v0.177.4/codex-rs/prompts/templates/guardian/policy.md";
    hash = "sha256-5rDPCi4cTKvAo3rCoLxCTd18iehdBJ4y0oGo226NPOY=";
  };
  python = pkgs.python3.withPackages (ps: [ ps.tomlkit ]);
  configure = pkgs.writeShellScript "codex-reviewer" ''
    exec ${python}/bin/python ${../config/codex/configure.py} "$1" ${upstream} ${../config/codex/review-policy.md} "''${@:2}"
  '';
in
{
  inherit configure;
  check = pkgs.runCommand "codex-reviewer-check" { } ''
    ${pkgs.python3}/bin/python ${../config/codex/test-reviewer.py} ${configure} ${upstream}
    touch "$out"
  '';
}
