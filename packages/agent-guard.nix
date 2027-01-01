{
  lib,
  stdenv,
  callPackage,
  shfmt,
  vale,
  writeShellApplication,
}:

let
  spinel = callPackage ./spinel.nix { };
  lint = writeShellApplication {
    name = "change-writing-lint";
    runtimeInputs = [ vale ];
    text = ''exec ${../skills/change-writing}/scripts/lint "$@"'';
  };
  source = lib.fileset.toSource {
    root = ../agent-hooks;
    fileset = lib.fileset.unions [
      ../agent-hooks/bin/agent-guard
      ../agent-hooks/lib/agent_hooks/cold_read.rb
      ../agent-hooks/lib/agent_hooks/guard.rb
      ../agent-hooks/lib/agent_hooks/git_repository.rb
      ../agent-hooks/lib/agent_hooks/worktree/path.rb
      ../agent-hooks/lib/agent_hooks/worktree/lease_decider.rb
      ../agent-hooks/lib/agent_hooks/worktree/state_file.rb
      ../agent-hooks/lib/agent_hooks/guard
      ../agent-hooks/lib/agent_hooks/codex.rb
      ../agent-hooks/lib/agent_hooks/shell_command.rb
    ];
  };
in
stdenv.mkDerivation {
  pname = "agent-guard";
  version = "0.1.0";
  src = source;

  nativeBuildInputs = [ spinel ];

  postPatch = ''
    substituteInPlace lib/agent_hooks/shell_command.rb \
      --replace-fail 'SHFMT = "shfmt"' 'SHFMT = "${lib.getExe shfmt}"'
    substituteInPlace bin/agent-guard \
      --replace-fail 'lint: "change-writing-lint"' 'lint: "${lib.getExe lint}"'
  '';

  buildPhase = ''
    runHook preBuild
    spinel -I lib bin/agent-guard -o agent-guard
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 agent-guard $out/bin/agent-guard
    runHook postInstall
  '';

  meta.mainProgram = "agent-guard";
}
