{
  fetchzip,
  fetchurl,
  runCommand,
  stdenv,
}:

let
  release = "https://github.com/pbakaus/impeccable/releases/download";
  skills = fetchzip {
    url = "${release}/skill-v4.13.22/universal.zip";
    hash = "sha256-vVCyS3q6Fmry3K7q0ZOnsUIuugqAWTdkeibM7McGsEk=";
    stripRoot = false;
  };
  version = "0.1.57";
  platform = if stdenv.hostPlatform.isAarch64 then "darwin-arm64" else "darwin-x64";
  engine = fetchurl {
    url = "${release}/engine-v${version}/impeccable-${platform}";
    sha256 =
      {
        darwin-arm64 = "3ce4718bc8d239c6f270d37efec5d137fe106d83875b7e69591d48517ece15cf";
        darwin-x64 = "c25e4df20461439e8febfb9b7c257e5792699b2217bb3c664a2cf44577e49d3d";
      }
      .${platform};
  };
in
runCommand "impeccable" { } ''
  install -Dm755 ${engine} "$out/bin/impeccable"
  for host in claude pi codex; do
    cp -R ${skills}/."$host"/skills/impeccable "$out/$host"
    scripts="$out/$host/scripts"
    test "$(cat "$scripts/VERSION")" = "${version}"
    chmod u+w "$scripts"
    mkdir -p "$scripts/bin/${platform}"
    ln -s "$out/bin/impeccable" "$scripts/bin/${platform}/impeccable"
  done
''
