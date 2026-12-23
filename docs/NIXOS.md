# NixOS

`install.sh` needs pacman, so on NixOS SekaiPop comes from the repo's flake instead (issue #157).
It has a Home Manager module that does the installer's per-user part (the shell, `qs`, fonts,
the tools the scripts call, the Hyprland config) and a NixOS module for the system part
(Hyprland and the services the panels talk to).

## Flake outputs

| Output | What it is |
|---|---|
| `packages.<system>.sekaipop` (`default`) | The `sekaipop/` folder in `share/sekaipop`, shaders rebuilt for nixpkgs' Qt, tests left out |
| `packages.<system>.quickshell` | Quickshell with QtMultimedia, image formats and SVG, from the same nixpkgs |
| `packages.<system>.google-sans-flex` | The shell's font |
| `homeManagerModules.default` | `programs.sekaipop.*` for your user |
| `nixosModules.default` | `programs.sekaipop.enable` for the system |

## Set up

In your `flake.nix`:

```nix
inputs.sekaipop = {
  url = "github:Blapples/SekaiPop";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

`follows` keeps one Qt for everything. The shaders and Quickshell come from the same nixpkgs
either way, so leave it out if you'd rather not.

System (`configuration.nix` or a module of it):

```nix
{ inputs, ... }:
{
  imports = [ inputs.sekaipop.nixosModules.default ];
  programs.sekaipop.enable = true;
}
```

This turns on Hyprland, NetworkManager, Bluetooth, UPower, power-profiles-daemon (unless you use
TLP), PipeWire with its Pulse server, gnome-keyring, dconf and polkit. Each one is only a
default, so your own setting wins.

Your user (Home Manager):

```nix
{ inputs, ... }:
{
  imports = [ inputs.sekaipop.homeManagerModules.default ];

  programs.sekaipop = {
    enable = true;

    # First contents of ~/.config/hypr/monitors.lua (optional). Settings >
    # Hyprland > Displays rewrites it later, so this only applies once.
    hyprland.monitors = ''
      hl.monitor({ output = "DP-1", mode = "2560x1440@144", position = "auto", scale = "auto" })
    '';

    # ~/.config/hypr/custom/<name>.lua, loaded after SekaiPop's defaults.
    hyprland.custom.variables = ''
      terminal = "foot"
    '';
  };
}
```

Rebuild, then log in to the plain **Hyprland** session (not "Hyprland (UWSM)"). The shell starts
from the Hyprland config, the same way it does on Arch.

## What goes where

| Path | |
|---|---|
| `~/.config/quickshell/sekaipop` | link to the store, so `qs -c sekaipop` finds it |
| `~/.config/hypr/hyprland.lua`, `hyprland/`, `hypridle.conf` | links to this repo's `hypr/` |
| `~/.config/hypr/custom/<name>.lua` | links, for each `hyprland.custom.<name>`; other names stay yours to write |
| `~/.config/hypr/sekaipop_overrides.lua`, `monitors.lua` | real files, copied in once when missing. The shell rewrites them |
| `~/.config/sekaipop`, `~/.local/state/sekaipop` | settings and state, as on Arch, never touched by Nix |

With `programs.sekaipop.hyprland.enable = false` nothing in `~/.config/hypr` is touched: keep
your own config and start the shell from it with `qs -c sekaipop -d` (the `--hypr merge`
idea). Home Manager's own `wayland.windowManager.hyprland` writes the same folder, so the module
refuses to build with both on.

## Options

| Option | Default | |
|---|---|---|
| `enable` | `false` | |
| `package` | the flake's `sekaipop` | |
| `quickshell` | the flake's `quickshell` | its Qt has to be the one `package` built the shaders with, so change both together |
| `runtimePackages` | install-deps.sh's core and feature packages | override to drop features, or add optional ones (`songrec`, `mpvpaper`, `kitty`) |
| `hyprland.enable` | `true` | install the Hyprland config |
| `hyprland.custom` | `{ }` | `custom/<name>.lua` files |
| `hyprland.monitors` | `null` | seed for `monitors.lua` |

## Updating

`nix flake update sekaipop`, rebuild, then restart the shell (<kbd>Ctrl</kbd> + <kbd>Super</kbd> +
<kbd>R</kbd>). Settings > About still says when a newer SekaiPop is out (the package keeps the
commit it was built from), but **Update now** can't swap a read-only store folder: it says to
update the flake instead. The Hyprland config updates with it, which `install.sh` only does when
you run it again.

## Not covered

- Arch-only features: the package update count (`checkupdates`), and the Wi-Fi / Bluetooth
  "Advanced" buttons unless you install `plasma-nm` / `blueman` yourself.
- External monitor brightness needs the I2C devices: `hardware.i2c.enable = true;` and your user
  in the `i2c` group.
- Fingerprint unlock works with `services.fprintd.enable = true;` (the PAM file points at
  fprintd's module in the store).
- The Discord voice plugin still builds through its own `install.sh`.
