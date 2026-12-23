# NixOS module: the system side of install-deps.sh (Hyprland and the
# services the shell's panels talk to). Everything is a default, so your own
# settings win. The shell itself is per user: see hm-module.nix.
{
  config,
  lib,
  ...
}:
let
  inherit (lib) mkDefault mkIf;
in
{
  options.programs.sekaipop.enable = lib.mkEnableOption "the system services SekaiPop uses";

  config = mkIf config.programs.sekaipop.enable {
    programs.hyprland.enable = mkDefault true;
    programs.dconf.enable = mkDefault true;
    security.polkit.enable = true;

    networking.networkmanager.enable = mkDefault true;
    hardware.bluetooth.enable = mkDefault true;
    services.upower.enable = mkDefault true;
    # power-profiles-daemon and TLP refuse to run together.
    services.power-profiles-daemon.enable = mkDefault (!config.services.tlp.enable);
    services.gnome.gnome-keyring.enable = mkDefault true;

    services.pipewire = {
      enable = mkDefault true;
      pulse.enable = mkDefault true;
      wireplumber.enable = mkDefault true;
    };
  };
}
