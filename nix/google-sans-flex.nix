# Google Sans Flex, the shell's own font (github.com/end-4/google-sans-flex).
{
  lib,
  stdenvNoCC,
  src,
}:
stdenvNoCC.mkDerivation {
  pname = "google-sans-flex";
  version = "0-unstable-${src.lastModifiedDate or "unknown"}";
  inherit src;

  installPhase = ''
    runHook preInstall
    install -Dm644 -t $out/share/fonts/truetype *.ttf
    runHook postInstall
  '';

  meta = {
    description = "Google Sans Flex variable font";
    homepage = "https://github.com/end-4/google-sans-flex";
    license = lib.licenses.ofl;
    platforms = lib.platforms.all;
  };
}
