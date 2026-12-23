# The sekaipop/ folder as a read-only store path ($out/share/sekaipop).
# Settings and state never live beside shell.qml (~/.config/sekaipop and
# ~/.local/state/sekaipop), so the shell runs from the store as it is.
{
  lib,
  stdenvNoCC,
  qt6,
  fprintd,
  rev ? null,
}:
stdenvNoCC.mkDerivation {
  pname = "sekaipop";
  version = lib.fileContents ../sekaipop/VERSION;

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.difference ../sekaipop ../sekaipop/tests;
  };

  nativeBuildInputs = [ qt6.qtshadertools ];

  dontConfigure = true;
  # Nothing here is a Qt binary; Quickshell is wrapped on its own.
  dontWrapQtApps = true;

  postPatch = ''
    patchShebangs sekaipop
    # NixOS has no global PAM module directory.
    substituteInPlace sekaipop/modules/sekai/lock/pam/lock-fingerprint \
      --replace-fail pam_fprintd.so ${fprintd}/lib/security/pam_fprintd.so
  '';

  # The shipped .qsb files are built for Qt 6.12; build them again for the Qt
  # this Quickshell runs on (what the README's shader fix does by hand).
  buildPhase = ''
    runHook preBuild
    bash sekaipop/shaders/compile-shaders.sh
    runHook postBuild
  '';

  # .source is the commit mark update-check.sh reads, so Settings > About
  # can still tell when a newer SekaiPop is out (it won't apply it: that is
  # a flake update).
  installPhase = ''
    runHook preInstall
    mkdir -p $out/share
    cp -r sekaipop $out/share/sekaipop
  ''
  + lib.optionalString (rev != null) ''
    printf 'commit=%s\nrepo=https://github.com/Blapples/SekaiPop.git\nref=main\n' ${rev} \
      > $out/share/sekaipop/.source
  ''
  + ''
    runHook postInstall
  '';

  meta = {
    description = "SekaiPop, a Quickshell desktop for Hyprland";
    homepage = "https://github.com/Blapples/SekaiPop";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
  };
}
