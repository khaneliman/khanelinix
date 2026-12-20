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

  wlroots = config.khanelinix.suites.wlroots.enable;
  layout = config.khanelinix.system.display.layout;
  controls = getExe (
    import ./controls.nix {
      inherit
        config
        desktop
        lib
        pkgs
        ;
    }
  );
  menu = position: label: actions: {
    inherit position label actions;
  };
  choices = position: label: command: {
    inherit position label;
    actions-command = command;
  };

  # Keep the panel out of screenshots and recordings.
  capture = label: command: {
    inherit label;
    command = "${getExe' config.services.swaync.package "swaync-client"} -cp -sw && exec ${command}";
  };
  record = getExe pkgs.khanelinix.record-screen;
  recording = target: label: [
    (capture "${label} with desktop audio" "${record} inline ${target} desktop")
    (capture "${label} with microphone" "${record} inline ${target} microphone")
    (capture "${label} without audio" "${record} inline ${target} silent")
  ];
  pactl = getExe' pkgs.pulseaudio "pactl";
  micLimit = 100;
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
  ]
  ++ lib.optional wlroots "slider#mic"
  ++ [ "backlight#KB" ]
  ++ lib.optional wlroots "buttons-grid"
  ++ [ "menubar" ];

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
    "slider#mic" = lib.mkIf wlroots {
      label = "   Mic level";
      # In 0.12.6 the missing integer properties become zero, not the schema defaults.
      max = micLimit;
      max_limit = micLimit;
      # SwayNC ignores out-of-range readings and otherwise shows the previous mic's level.
      cmd_getter = ''
        LC_ALL=C ${pactl} get-source-volume @DEFAULT_SOURCE@ |
          ${getExe pkgs.gawk} -F ' / ' -v max=${toString micLimit} 'NR == 1 { n = int($2); print (n > max ? max : n) }'
      '';
      cmd_setter = "${pactl} set-source-volume @DEFAULT_SOURCE@ $value%";
    };
    "backlight#KB" = {
      label = "   Keyboard";
      device = "corsair::kbd_backlight";
      subsystem = "leds";
    };
    buttons-grid = lib.mkIf wlroots {
      buttons-per-row = 3;
      actions = [
        {
          label = "   Mute sound";
          type = "toggle";
          command = "${pactl} set-sink-mute @DEFAULT_SINK@ $SWAYNC_TOGGLE_STATE";
          update-command = "LC_ALL=C ${pactl} get-sink-mute @DEFAULT_SINK@ | ${getExe pkgs.gnugrep} -q yes && echo true || echo false";
        }
        {
          label = "   Mute mic";
          type = "toggle";
          command = "desktop-audio mic";
          update-command = "desktop-audio mic-status";
        }
        {
          label = "   Meeting mode";
          type = "toggle";
          command = "meeting-mode";
          update-command = "meeting-mode status";
        }
      ];
    };
    menubar = {
      stacked = true;
      "menu#audio" = lib.mkIf wlroots (choices "left" "   Audio" "desktop-audio inline");
      "menu#paired" = lib.mkIf (osConfig.hardware.bluetooth.enable or true) (
        choices "left" "   Bluetooth" "${controls} bluetooth"
      );
      "menu#display" = lib.mkIf (wlroots && layout != null && builtins.length layout.outputs > 1) (
        menu "left" "   Displays" [
          {
            label = "All displays";
            command = "display-profiles --inline default";
          }
          {
            label = "Ultrawide only";
            command = "display-profiles --inline ultrawide";
          }
          {
            label = "Presentation display only";
            command = "display-profiles --inline presentation";
          }
        ]
      );
      "menu#network" = choices "left" "   Network" (
        if desktop.network.networkManager then
          "${controls} network"
        else
          desktop.network.inline config.services.swaync.package
      );

      "menu#capture" = lib.mkIf wlroots (
        menu "right" "   Capture" [
          (capture "Copy display" "desktop-capture screen copy")
          (capture "Copy selection" "desktop-capture area copy")
          (capture "Copy active window" "desktop-capture window copy")
          (capture "Save selection" "desktop-capture area save")
          (capture "Annotate selection" "desktop-capture area annotate")
        ]
      );
      "menu#power" = lib.mkIf (desktop.power != [ ]) (choices "right" "   Power" "${controls} power");
      "menu#clip" = menu "right" "   Record" (
        recording "screen" "Display"
        ++ recording "area" "Selection"
        ++ [ (capture "Stop and save recording" "${record} inline stop") ]
      );
      "menu#session" = choices "right" "   Session" "${controls} session";
    };
  };
}
