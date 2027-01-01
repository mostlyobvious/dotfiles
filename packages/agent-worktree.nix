{
  lib,
  stdenv,
  callPackage,
  shfmt,
}:

let
  spinel = callPackage ./spinel.nix { };
  source = lib.fileset.toSource {
    root = ../agent-hooks;
    fileset = lib.fileset.unions [
      ../agent-hooks/bin/agent-worktree
      ../agent-hooks/lib/agent_hooks/codex.rb
      ../agent-hooks/lib/agent_hooks/shell_command.rb
      ../agent-hooks/lib/agent_hooks/git_repository.rb
      ../agent-hooks/lib/agent_hooks/worktree.rb
      ../agent-hooks/lib/agent_hooks/worktree
    ];
  };
in
stdenv.mkDerivation {
  pname = "agent-worktree";
  version = "0.1.0";
  src = source;

  nativeBuildInputs = [ spinel ];

  postPatch = ''
    substituteInPlace lib/agent_hooks/shell_command.rb \
      --replace-fail 'SHFMT = "shfmt"' 'SHFMT = "${lib.getExe shfmt}"'
  '';

  buildPhase = ''
    runHook preBuild
    spinel -I lib bin/agent-worktree -o agent-worktree
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 agent-worktree $out/bin/agent-worktree
    runHook postInstall
  '';

  meta.mainProgram = "agent-worktree";
}
