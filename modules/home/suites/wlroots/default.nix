{
  config,
  lib,
  osConfig ? { },

  pkgs,
  ...
}:
let
  inherit (lib) mkIf mkDefault;
  inherit (lib.khanelinix) enabled;
  inherit (pkgs.stdenv.hostPlatform) isLinux;

  cfg = config.khanelinix.suites.wlroots;
  waylandSessionStop = pkgs.writeShellScriptBin "wayland-session-stop" ''
    set -u

    # A compositor exit leaves no trace of its requester. Record the caller
    # so the journal can distinguish a deliberate logout from anything else.
    parent="$(${lib.getExe' pkgs.procps "ps"} -o comm= -p "$PPID" 2>/dev/null || true)"
    ${lib.getExe' pkgs.util-linux "logger"} -t wayland-session-stop \
      "requested by ''${parent:-unknown} (ppid $PPID) in session ''${XDG_SESSION_ID:-unset}"

    stop_hyprland() {
      command -v hyprctl >/dev/null 2>&1 && hyprctl dispatch exit && exit 0
    }

    stop_sway() {
      command -v swaymsg >/dev/null 2>&1 && swaymsg exit && exit 0
    }

    stop_niri() {
      command -v niri >/dev/null 2>&1 && niri msg action quit && exit 0
    }

    desktop="''${XDG_CURRENT_DESKTOP:-}"

    case "$desktop" in
      *Hyprland* | *hyprland*) stop_hyprland ;;
      *Sway* | *sway*) stop_sway ;;
      *Niri* | *niri*) stop_niri ;;
    esac

    [ -n "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && stop_hyprland
    [ -n "''${SWAYSOCK:-}" ] && stop_sway
    [ -n "''${NIRI_SOCKET:-}" ] && stop_niri

    if [ -n "''${XDG_SESSION_ID:-}" ]; then
      exec loginctl terminate-session "$XDG_SESSION_ID"
    fi

    echo "wayland-session-stop: XDG_SESSION_ID is unset" >&2
    exit 1
  '';
in
{
  options.khanelinix.suites.wlroots = {
    enable = lib.mkEnableOption "common wlroots configuration";
  };

  config = lib.mkMerge [
    (mkIf cfg.enable {
      assertions = [
        {
          assertion = isLinux;
          message = "wlroots is only available on linux";
        }
      ];
    })
    (mkIf (cfg.enable && isLinux) {
      home.packages = with pkgs; [
        waylandSessionStop
        (import ./audio.nix { inherit pkgs; })
        (import ./capture.nix { inherit config lib pkgs; })
        (import ./levels.nix { inherit pkgs; })
        khanelinix.record-screen
        wdisplays
        wl-clipboard
        wlr-randr
        wl-screenrec
      ];

      khanelinix = {
        programs = {
          graphical = {
            addons = {
              electron-support = mkDefault enabled;
              satty = mkDefault enabled;
              swappy = mkDefault enabled;
              swaync = mkDefault enabled;
              wlogout = mkDefault enabled;
            };

            bars = {
              waybar = mkDefault enabled;
            };
          };
        };

        services = {
          cliphist = mkDefault enabled;
          voxtype = mkDefault enabled;
          wl-clip-persist = mkDefault enabled;
          # NOTE: doesn't provide anything extra compared to nixos module
          # keyring = mkDefault enabled;
        };
      };

      services = {
        swayosd = {
          enable = true;
          topMargin = 0.85;
          stylePath =
            let
              colors = config.khanelinix.theme.active;
            in
            pkgs.writeText "swayosd.css" /* css */ ''
              window#osd {
                background: ${colors.background};
                border: 1px solid ${colors.border};
                border-radius: 18px;
              }
              #container { margin: 18px 24px; }
              window#osd image, window#osd label { color: ${colors.foreground}; }
              label { font: 600 15px "Inter", sans-serif; }
              trough, progress { min-height: 7px; border: none; border-radius: 8px; }
              trough { background: ${colors.surfaceRaised}; }
              progress { min-width: 2px; background: ${colors.accent}; }
            '';
        };

        network-manager-applet.enable = mkDefault (osConfig.networking.networkmanager.enable or true);
        blueman-applet.enable = mkDefault (
          !(osConfig.services.blueman.enable or false) || !(osConfig.services.blueman.withApplet or true)
        );
      };
    })
  ];
}
