{
  config,
  lib,
  osConfig ? { },
  pkgs,
}:
let
  inherit (lib) getExe getExe';
  layout = config.khanelinix.system.display.layout;

  network = import (lib.getFile "modules/home/programs/graphical/network-action.nix") {
    inherit lib osConfig pkgs;
  };

  launch = label: command: {
    inherit label;
    command = "${getExe' config.services.swaync.package "swaync-client"} -cp -sw && exec ${command}";
  };

  profiles = osConfig.services.power-profiles-daemon or { };
  profile = label: mode: {
    inherit label;
    command = "${
      getExe' (profiles.package or pkgs.power-profiles-daemon) "powerprofilesctl"
    } set ${mode}";
  };

  record = getExe pkgs.khanelinix.record-screen;
  screenshot = pkgs.writeShellScript "swaync-screenshot" ''
    set -eu
    desktop="''${XDG_CURRENT_DESKTOP:-}"
    if [[ :''${desktop,,}: == *:hyprland:* || ( -z $desktop && -n ''${HYPRLAND_INSTANCE_SIGNATURE:-} ) ]]; then
      if [[ $1 == area ]]; then
        exec ${getExe pkgs.grimblast} --notify --freeze save area
      fi
      exec ${getExe pkgs.grimblast} --notify save screen
    fi

    args=()
    if [[ $1 == area ]]; then
      geometry=$(${getExe pkgs.slurp}) || exit 0
      [[ -n $geometry ]] || exit 0
      args=(-g "$geometry")
    fi

    # Don't replace the clipboard if the compositor rejects the capture.
    image=$(${getExe' pkgs.coreutils "mktemp"} --tmpdir="$XDG_RUNTIME_DIR" swaync.XXXXXXXX.png)
    trap '${getExe' pkgs.coreutils "rm"} -f "$image"' EXIT
    ${getExe pkgs.grim} "''${args[@]}" "$image"
    ${getExe' pkgs.wl-clipboard "wl-copy"} --type image/png < "$image"
  '';

  # Keep destructive actions in a separate chooser, away from the menu opener.
  session =
    if config.programs.wlogout.enable then
      if config.programs.wlogout.package == null then
        "wlogout"
      else
        getExe config.programs.wlogout.package
    else
      pkgs.writeShellScript "swaync-session" ''
        set -eu
        choice=$(${getExe pkgs.zenity} --list --title=Session --column=Action \
          ${
            lib.optionalString (config.programs.swaylock.enable || config.programs.hyprlock.enable) "Lock"
          } \
          ${lib.optionalString config.khanelinix.suites.wlroots.enable ''"Log out"''} Restart "Shut down") || exit 0
        case "$choice" in
          Lock)
            ${import (lib.getFile "modules/home/programs/graphical/screenlockers/menu-command.nix") {
              inherit config lib;
            }}
            ;;
          "Log out") exec wayland-session-stop ;;
          Restart) exec ${getExe' pkgs.systemd "systemctl"} reboot ;;
          "Shut down") exec ${getExe' pkgs.systemd "systemctl"} poweroff ;;
        esac
      '';
in
{
  "$schema" = "/etc/xdg/swaync/configSchema.json";
  control-center-height = -1;
  control-center-margin-left = 12;
  control-center-margin-right = 12;
  control-center-margin-top = 12;
  control-center-width = 480;
  fit-to-screen = false;
  layer = "top";
  notification-body-image-height = 120;
  notification-body-image-width = 240;
  notification-window-width = 460;
  text-empty = "All caught up";
  timeout = 8;
  timeout-low = 4;
  transition-time = 220;

  widgets = [
    "title"
    "dnd"
    "notifications"
    "mpris"
    "volume"
    "backlight#KB"
    "buttons-grid"
    "menubar"
  ];

  widget-config = {
    title.button-text = "Clear all";
    dnd.text = "   Do not disturb";
    notifications.vexpand = true;
    mpris = {
      autohide = true;
      show-album-art = "when-available";
    };
    volume = {
      label = "   Volume";
      show-per-app = true;
      show-per-app-label = true;
      expand-button-label = "Mixer  ";
      collapse-button-label = "Mixer  ";
      empty-list-label = "No apps playing audio";
    };
    "backlight#KB" = {
      label = "   Keyboard";
      device = "corsair::kbd_backlight";
      subsystem = "leds";
    };
    buttons-grid = {
      buttons-per-row = 2;
      actions = [
        (launch "   ${network.label}   ↗" network.command)
        (launch "   Bluetooth   ↗" (getExe' pkgs.blueman "blueman-manager"))
      ]
      ++ lib.optionals config.khanelinix.suites.wlroots.enable [
        (launch "   Audio devices   ↗" "desktop-audio")
        (
          if layout != null && builtins.length layout.outputs > 1 then
            launch "   Display profiles   ↗" "display-profiles"
          else
            launch "   Audio mixer   ↗" "pwvucontrol"
        )
        {
          label = "   Mute mic";
          type = "toggle";
          command = "desktop-level mic";
          update-command = "desktop-level mic-status";
        }
        (
          (launch "   Meeting mode" "meeting-mode")
          // {
            type = "toggle";
            update-command = "meeting-mode status";
          }
        )
      ];
    };
    menubar = {
      "menu#powermode-buttons" = lib.mkIf (profiles.enable or false) {
        label = "   Power mode  ";
        position = "left";
        actions = [
          (profile "Performance" "performance")
          (profile "Balanced" "balanced")
          (profile "Power saver" "power-saver")
        ];
      };
      "menu#screenshot-buttons" = {
        label = "   Capture  ";
        position = "left";
        actions = [
          (launch "Screenshot full screen" "${screenshot} screen")
          (launch "Screenshot selection" "${screenshot} area")
          (launch "Record region" "${record} area")
          (launch "Record screen" "${record} screen")
          (launch "Stop recording" "${record} stop")
        ];
      };
      "buttons#session" = {
        position = "right";
        actions = [ (launch "   Session   ↗" session) ];
      };
    };
  };
}
