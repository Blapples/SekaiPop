{
  # NixOS / Home Manager support for SekaiPop. How to use it: docs/NIXOS.md.
  description = "SekaiPop: a Quickshell desktop for Hyprland";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    quickshell = {
      url = "git+https://git.outfoxxed.me/outfoxxed/quickshell";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The shell's font, from the same repo install-deps.sh clones.
    google-sans-flex = {
      url = "github:end-4/google-sans-flex";
      flake = false;
    };
  };

  outputs =
    inputs@{ self, nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: rec {
        # The shell folder (share/sekaipop), shaders built for this nixpkgs' Qt.
        sekaipop = pkgs.callPackage ./nix/package.nix { rev = self.rev or null; };
        default = sekaipop;

        # Quickshell with the extra Qt modules the shell imports (video
        # wallpapers, webp/svg images). Same nixpkgs as the shaders above, so
        # their Qt versions match.
        quickshell = inputs.quickshell.packages.${pkgs.stdenv.hostPlatform.system}.default.withModules (
          with pkgs.qt6;
          [
            qtimageformats
            qtmultimedia
            qtsvg
          ]
        );

        google-sans-flex = pkgs.callPackage ./nix/google-sans-flex.nix { src = inputs.google-sans-flex; };
      });

      homeManagerModules.default = import ./nix/hm-module.nix self;
      nixosModules.default = ./nix/nixos-module.nix;

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
