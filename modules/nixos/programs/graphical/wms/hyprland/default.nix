{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    makeBinPath
    mkIf
    types
    ;
  inherit (lib.khanelinix) mkOpt enabled;

  cfg = config.khanelinix.programs.graphical.wms.hyprland;

  programs = makeBinPath (
    with pkgs;
    [
      config.programs.hyprland.package
      coreutils
      libnotify
      kitty
      swaynotificationcenter
    ]
  );
in
{
  options.khanelinix.programs.graphical.wms.hyprland = {
    enable = lib.mkEnableOption "Hyprland";
    enableDebug = lib.mkEnableOption "debug mode";
    customConfigFiles =
      mkOpt types.attrs { }
        "Custom configuration files that can be used to override the default files.";
    customFiles = mkOpt types.attrs { } "Custom files that can be used to override the default files.";
    wallpaper = mkOpt (types.nullOr types.package) null "The wallpaper to display.";
    gamemode.vrr.enable = lib.mkEnableOption "toggling Hyprland VRR mode during gamemode (only for VRR-capable displays)";
  };

  config = mkIf cfg.enable {

    environment = {
      sessionVariables = lib.mkIf (!config.programs.hyprland.withUWSM) {
        HYPRCURSOR_THEME = config.khanelinix.theme.cursor.name;
        HYPRCURSOR_SIZE = "${toString config.khanelinix.theme.cursor.size}";
      };
    };

    programs = {
      hyprland = {
        enable = true;

        package = pkgs.hyprland.override { debug = cfg.enableDebug; };
      };
    };

    khanelinix = {
      display-managers = {
        sddm = {
          enable = true;
        };
      };

      home = {
        configFile = {
          "hypr/assets/square.png".source = ./hypr/assets/square.png;
          "hypr/assets/diamond.png".source = ./hypr/assets/diamond.png;
        }
        // lib.optionalAttrs config.programs.hyprland.withUWSM {
          "uwsm/env-hyprland".text =
            /* Bash */ ''
              export XDG_CURRENT_DESKTOP=Hyprland
              export XDG_SESSION_TYPE=wayland
              export XDG_SESSION_DESKTOP=Hyprland
              export HYPRCURSOR_THEME=${config.khanelinix.theme.cursor.name};
              export HYPRCURSOR_SIZE=${toString config.khanelinix.theme.cursor.size};
            ''
            + lib.optionalString cfg.enableDebug /* Bash */ ''
              export AQ_TRACE=1;
              export HYPRLAND_TRACE=1;
            '';
        }
        // cfg.customConfigFiles;

        file = { } // cfg.customFiles;
      };

      programs = {
        graphical = {
          apps = {
            gnome-disks = enabled;
            partitionmanager = enabled;
          };

          addons = {
            gamemode = {
              startscript = /* bash */ ''
                export PATH=$PATH:${programs}
                export HYPRLAND_INSTANCE_SIGNATURE=$(command ls -t $XDG_RUNTIME_DIR/hypr | head -n 1)

                LOG_FILE="$XDG_RUNTIME_DIR/gamemode-start.log"
                echo "=== Gamemode Start: $(date) ===" > "$LOG_FILE"

                hyprctl eval '${
                  lib.concatStringsSep " " (
                    [
                      "hl.config({"
                      "animations = { enabled = false },"
                      "decoration = { shadow = { enabled = false }, blur = { enabled = false }, active_opacity = 1.0, inactive_opacity = 1.0, fullscreen_opacity = 1.0 },"
                      "debug = { vfr = false },"
                    ]
                    ++ lib.optional cfg.gamemode.vrr.enable "misc = { vrr = 2 },"
                    ++ [ "})" ]
                  )
                }'

                echo "Setting kitty opacity to 1.0..." >> "$LOG_FILE"
                for socket in $XDG_RUNTIME_DIR/kitty-*; do
                  [ -S "$socket" ] && kitten @ --to unix:"$socket" set-background-opacity 1.0 2>&1 | tee -a "$LOG_FILE"
                done

                echo "Inhibiting notification popups..." >> "$LOG_FILE"
                swaync-client -sw --inhibitor-add gamemode 2>&1 | tee -a "$LOG_FILE" || echo "✗ swaync-client failed" >> "$LOG_FILE"

                # echo "Hiding waybar..." >> "$LOG_FILE"
                # pkill -SIGUSR1 waybar 2>&1 | tee -a "$LOG_FILE" || echo "✗ waybar toggle failed" >> "$LOG_FILE"

                echo "=== Gamemode Start Complete ===" >> "$LOG_FILE"
                notify-send -a 'Gamemode' 'Optimizations activated' -u 'low'
              '';

              endscript = /* bash */ ''
                export PATH=$PATH:${programs}
                export HYPRLAND_INSTANCE_SIGNATURE=$(command ls -t $XDG_RUNTIME_DIR/hypr | head -n 1)

                LOG_FILE="$XDG_RUNTIME_DIR/gamemode-end.log"
                echo "=== Gamemode End: $(date) ===" > "$LOG_FILE"

                hyprctl eval '${
                  lib.concatStringsSep " " (
                    [
                      "hl.config({"
                      "animations = { enabled = true },"
                      "decoration = { shadow = { enabled = true }, blur = { enabled = true }, active_opacity = 0.95, inactive_opacity = 0.9, fullscreen_opacity = 1.0 },"
                      "debug = { vfr = true },"
                    ]
                    ++ lib.optional cfg.gamemode.vrr.enable "misc = { vrr = 0 },"
                    ++ [ "})" ]
                  )
                }'

                echo "Restoring kitty opacity to 0.90..." >> "$LOG_FILE"
                for socket in $XDG_RUNTIME_DIR/kitty-*; do
                  [ -S "$socket" ] && kitten @ --to unix:"$socket" set-background-opacity 0.90 2>&1 | tee -a "$LOG_FILE"
                done

                echo "Releasing the game notification inhibitor..." >> "$LOG_FILE"
                swaync-client -sw --inhibitor-remove gamemode 2>&1 | tee -a "$LOG_FILE" || echo "✗ swaync-client restore failed" >> "$LOG_FILE"

                # echo "Showing waybar..." >> "$LOG_FILE"
                # pkill -SIGUSR1 waybar 2>&1 | tee -a "$LOG_FILE" || echo "✗ waybar restore failed" >> "$LOG_FILE"

                echo "=== Gamemode End Complete ===" >> "$LOG_FILE"
                notify-send -a 'Gamemode' 'Optimizations deactivated' -u 'low'
              '';
            };
          };

          file-managers = {
            nautilus = enabled;
          };
        };
      };

      security = {
        keyring = enabled;
        polkit = enabled;
      };

      suites = {
        wlroots = enabled;
      };

      theme = {
        gtk = enabled;
        qt = enabled;
      };
    };
  };
}
