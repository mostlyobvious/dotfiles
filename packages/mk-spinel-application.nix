{
  lib,
  stdenv,
  callPackage,
  shfmt,
}:

{
  name,
  sources,
  postPatch ? "",
}:

stdenv.mkDerivation {
  pname = name;
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../agent-hooks;
    fileset = lib.fileset.unions ([ ../agent-hooks/bin/${name} ] ++ sources);
  };

  nativeBuildInputs = [ (callPackage ./spinel.nix { }) ];

  postPatch =
    lib.optionalString (builtins.elem ../agent-hooks/lib/agent_hooks/shell_command.rb sources) ''
      substituteInPlace lib/agent_hooks/shell_command.rb \
        --replace-fail 'SHFMT = "shfmt"' 'SHFMT = "${lib.getExe shfmt}"'
    ''
    + postPatch;

  buildPhase = ''
    runHook preBuild
    spinel -I lib bin/${name} -o ${name}
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 ${name} $out/bin/${name}
    runHook postInstall
  '';

  meta.mainProgram = name;
}
