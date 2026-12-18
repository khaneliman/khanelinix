{
  config,
  lib,
  osConfig ? { },
  pkgs,
}:
let
  inherit (lib) getExe getExe';
  desktop = import ../../desktop-actions.nix {
    inherit
      config
      lib
      osConfig
      pkgs
      ;
  };

  launch = label: command: {
    inherit label;
    command = "${getExe' config.services.swaync.package "swaync-client"} -cp -sw && exec ${command}";
  };

  record = getExe pkgs.khanelinix.record-screen;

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
  control-center-margin-bottom = 12;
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
    notifications.vexpand = false;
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
      actions =
        map (item: launch "${item.icon}   ${item.label}   ↗" item.command) desktop.settings
        ++ lib.optionals config.khanelinix.suites.wlroots.enable [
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
      "menu#powermode-buttons" = lib.mkIf (desktop.power != [ ]) {
        label = "   Power mode  ";
        position = "left";
        actions = map (profile: { inherit (profile) label command; }) desktop.power;
      };
      "menu#screenshot-buttons" = {
        label = "   Capture  ";
        position = "left";
        actions =
          lib.optionals config.khanelinix.suites.wlroots.enable [
            (launch "Copy display" "desktop-capture screen copy")
            (launch "Copy selection" "desktop-capture area copy")
            (launch "Copy active window" "desktop-capture window copy")
            (launch "Save selection" "desktop-capture area save")
            (launch "Annotate selection" "desktop-capture area annotate")
          ]
          ++ [
            (launch "Recording options…" "${record} options")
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
