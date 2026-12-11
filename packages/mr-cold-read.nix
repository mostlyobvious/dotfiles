{
  lib,
  stdenv,
  callPackage,
  claude,
}:

let
  spinel = callPackage ./spinel.nix { };
  source = lib.fileset.toSource {
    root = ../agent-hooks;
    fileset = lib.fileset.unions [
      ../agent-hooks/bin/mr-cold-read
      ../agent-hooks/lib/agent_hooks/cold_read.rb
    ];
  };
in
stdenv.mkDerivation {
  pname = "mr-cold-read";
  version = "0.1.0";
  src = source;

  nativeBuildInputs = [ spinel ];

  postPatch = ''
    substituteInPlace lib/agent_hooks/cold_read.rb \
      --replace-fail 'CLAUDE = "claude"' 'CLAUDE = "${lib.getExe claude}"'
  '';

  buildPhase = ''
    runHook preBuild
    spinel -I lib bin/mr-cold-read -o mr-cold-read
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 mr-cold-read $out/bin/mr-cold-read
    runHook postInstall
  '';

  meta.mainProgram = "mr-cold-read";
}
