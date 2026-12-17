{
  config,
  lib,
  osConfig ? { },
  tailscaleEnabled ? (import ./tailscale.nix { inherit config lib osConfig; }).enabled,
  ...
}:
{
  "group/audio" = {
    orientation = "horizontal";
    drawer = {
      transition-duration = 500;
      transition-left-to-right = false;
    };
    modules = [
      "pulseaudio"
      "pulseaudio/slider"
    ];
  };

  "group/control-center" = {
    orientation = "horizontal";
    modules =
      lib.optionals config.khanelinix.programs.graphical.wms.hyprland.enable [ "custom/hyprsunset" ]
      ++ [
        "gamemode"
        "idle_inhibitor"
        "systemd-failed-units"
        "custom/control-center-divider"
        "custom/codexbar"
        "custom/notification"
      ]
      ++ lib.optionals (config.khanelinix.services.sops.enable or false) [ "custom/github" ]
      ++ [ "custom/control-center-divider" ]
      ++ lib.optionals tailscaleEnabled [ "custom/tailscale" ]
      ++ lib.optionals (config.services.swaync.enable && config.khanelinix.suites.wlroots.enable) [
        "custom/meeting"
      ]
      ++ lib.optionals (config.khanelinix.services.voxtype.enable or false) [ "custom/voxtype-ai" ]
      ++ [
        "custom/recording"
        "custom/privacy"
        "bluetooth"
        "custom/control-center-divider"
        "group/audio"
      ];
  };

  "group/tray" = {
    orientation = "horizontal";
    modules = [ "tray" ];
  };

  "group/stats" = {
    orientation = "horizontal";
    modules = [
      "network"
      "cpu"
      "memory"
      "disk"
      "temperature"
    ];
  };

  "group/stats-drawer" = {
    orientation = "horizontal";
    drawer = {
      transition-duration = 500;
      transition-left-to-right = false;
    };
    modules = [
      "custom/separator-right"
      "network"
      "cpu"
      "memory"
      "disk"
      "temperature"
    ];
  };

  "group/tray-drawer" = {
    orientation = "horizontal";
    drawer = {
      transition-duration = 500;
      transition-left-to-right = false;
    };
    modules = [
      "custom/separator-right"
      "tray"
    ];
  };
}
