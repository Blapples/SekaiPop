# Home Manager module: what install.sh does for one user. Links the shell to
# ~/.config/quickshell/sekaipop, puts Quickshell (as `qs`), the fonts and the
# tools the shell's scripts call on PATH, and installs the Hyprland config.
self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;
  cfg = config.programs.sekaipop;
  flakePkgs = self.packages.${pkgs.stdenv.hostPlatform.system};
  hyprDir = "${config.xdg.configHome}/hypr";

  # Files the shell (Settings, Game Mode, Displays) rewrites: copied in once
  # when missing, never linked.
  seeds = {
    "sekaipop_overrides.lua" = "${self}/hypr/sekaipop_overrides.lua";
  }
  // lib.optionalAttrs (cfg.hyprland.monitors != null) {
    "monitors.lua" = pkgs.writeText "sekaipop-monitors.lua" cfg.hyprland.monitors;
  };
in
{
  options.programs.sekaipop = {
    enable = mkEnableOption "the SekaiPop desktop shell";

    package = mkOption {
      type = types.package;
      default = flakePkgs.sekaipop;
      defaultText = lib.literalExpression "sekaipop.packages.\${system}.sekaipop";
      description = "The shell folder (share/sekaipop).";
    };

    quickshell = mkOption {
      type = types.package;
      default = flakePkgs.quickshell;
      defaultText = lib.literalExpression "sekaipop.packages.\${system}.quickshell";
      description = ''
        Quickshell that runs the shell, installed as `qs`. Its Qt must be the
        one `package` compiled the shaders with, so change both together.
      '';
    };

    runtimePackages = mkOption {
      type = types.listOf types.package;
      default = with pkgs; [
        # Core
        bash
        curl
        jq
        git
        libnotify
        wl-clipboard
        xdg-utils
        xdg-user-dirs
        pulseaudio # pactl / parec / paplay; pipewire-pulse answers them
        wireplumber
        networkmanager
        bluez
        upower
        power-profiles-daemon
        (python3.withPackages (ps: [ ps.numpy ]))
        # Themes
        matugen
        adw-gtk3
        dconf
        glib
        xrdb
        # Music
        cava
        easyeffects
        playerctl
        ffmpeg
        # Screenshots, OCR, recording, colour picker
        grim
        slurp
        swappy
        tesseract
        imagemagick
        wf-recorder
        hyprpicker
        # Clipboard, emoji, typing
        cliphist
        wtype
        # Night light, brightness, idle
        hyprsunset
        brightnessctl
        ddcutil
        hypridle
        # Dialogs, sounds
        zenity
        libcanberra-gtk3
        sound-theme-freedesktop
      ];
      defaultText = lib.literalMD "the core and feature packages from install-deps.sh";
      description = ''
        Programs the shell's scripts and keybinds call by name. Override to
        drop features you don't use, or add optional ones (`songrec`,
        `mpvpaper`, `kitty`).
      '';
    };

    hyprland = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Install SekaiPop's Hyprland config (Lua, Hyprland 0.55+) in
          ~/.config/hypr: `hyprland.lua`, `hyprland/` and `hypridle.conf` are
          linked read-only; `sekaipop_overrides.lua` is copied in once and stays
          the shell's to rewrite. Turn off to keep your own config and start
          the shell yourself (`qs -c sekaipop -d`).
        '';
      };

      custom = mkOption {
        type = types.attrsOf types.lines;
        default = { };
        example = lib.literalExpression ''
          {
            variables = '''
              terminal = "foot"
            ''';
            keybinds = '''
              hl.bind("SUPER + B", hl.dsp.exec_cmd("firefox"), { description = "Apps: Browser" })
            ''';
          }
        '';
        description = ''
          Files for ~/.config/hypr/custom/<name>.lua (env, variables, execs,
          general, rules, keybinds), loaded after SekaiPop's defaults. Names
          not set here are left alone, so you can still write them by hand.
        '';
      };

      monitors = mkOption {
        type = types.nullOr types.lines;
        default = null;
        example = ''
          hl.monitor({ output = "DP-1", mode = "2560x1440@144", position = "auto", scale = "auto" })
        '';
        description = ''
          First contents of ~/.config/hypr/monitors.lua, copied in only when the
          file is missing: Settings > Hyprland > Displays rewrites it. Without
          it Hyprland's default (preferred mode, auto position) applies until
          you set the screens there.
        '';
      };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = !(cfg.hyprland.enable && config.wayland.windowManager.hyprland.enable);
        message = ''
          programs.sekaipop.hyprland.enable installs its own ~/.config/hypr;
          turn off wayland.windowManager.hyprland, or set
          programs.sekaipop.hyprland.enable = false to keep yours.
        '';
      }
    ];

    home.packages = [
      cfg.quickshell
      flakePkgs.google-sans-flex
      pkgs.material-symbols
    ]
    ++ cfg.runtimePackages;

    fonts.fontconfig.enable = lib.mkDefault true;

    # `qs -c sekaipop` (the Hyprland config, ipc calls, restart-shell.sh)
    # looks the config up here.
    xdg.configFile = {
      "quickshell/sekaipop".source = "${cfg.package}/share/sekaipop";
    }
    // lib.optionalAttrs cfg.hyprland.enable (
      {
        "hypr/hyprland.lua".source = "${self}/hypr/hyprland.lua";
        "hypr/hypridle.conf".source = "${self}/hypr/hypridle.conf";
        "hypr/hyprland" = {
          source = "${self}/hypr/hyprland";
          recursive = true;
        };
      }
      // lib.mapAttrs' (
        name: text: lib.nameValuePair "hypr/custom/${name}.lua" { inherit text; }
      ) cfg.hyprland.custom
    );

    home.activation.sekaipopSeeds = mkIf cfg.hyprland.enable (
      lib.hm.dag.entryAfter [ "linkGeneration" ] (
        lib.concatStrings (
          lib.mapAttrsToList (name: seed: ''
            if [ ! -e "${hyprDir}/${name}" ]; then
              run rm -f "${hyprDir}/${name}"
              run install -Dm644 ${seed} "${hyprDir}/${name}"
            fi
          '') seeds
        )
      )
    );
  };
}
