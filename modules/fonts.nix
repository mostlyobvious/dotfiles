{
  pkgs,
  lib,
  inputs,
  ...
}:

let
  fontPkg =
    { pname, zip }:
    pkgs.stdenvNoCC.mkDerivation {
      inherit pname;
      version = inputs.fonts.shortRev or "unstable";
      src = "${inputs.fonts}/${zip}";
      nativeBuildInputs = [ pkgs.unzip ];
      sourceRoot = ".";
      installPhase = ''
        runHook preInstall
        # -not -name '._*' drops the AppleDouble sidecars macOS zips carry.
        find . -iname '*.otf' -not -name '._*' -exec install -Dm444 -t $out/share/fonts/opentype {} +
        find . -iname '*.ttf' -not -name '._*' -exec install -Dm444 -t $out/share/fonts/truetype {} +
        runHook postInstall
      '';
      meta.license = lib.licenses.unfree;
    };
in
{
  home.packages = [
    (fontPkg {
      pname = "berkeley-mono";
      zip = "BerkeleyMono.zip";
    })
    (fontPkg {
      pname = "pragmatapro";
      zip = "PragmataPro.zip";
    })
  ];
}
