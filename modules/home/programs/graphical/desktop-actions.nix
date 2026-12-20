{
  config,
  lib,
  osConfig,
  pkgs,
}:
let
  layout = config.khanelinix.system.display.layout;
  network = import ./network-action.nix { inherit lib osConfig pkgs; };
  setting = name: icon: label: command: {
    inherit
      name
      icon
      label
      command
      ;
  };

  profiles = osConfig.services.power-profiles-daemon or { };
  profile = label: mode: {
    inherit label mode;
    command = "${
      lib.getExe' (profiles.package or pkgs.power-profiles-daemon) "powerprofilesctl"
    } set ${mode}";
  };
in
{
  inherit network;

  settings = [
    (setting "network-settings" "" network.label network.command)
    (setting "bluetooth-settings" "" "Bluetooth" (lib.getExe' pkgs.blueman "blueman-manager"))
  ]
  ++ lib.optionals config.khanelinix.suites.wlroots.enable [
    (setting "audio-devices" "" "Audio devices" "desktop-audio")
    (
      if layout != null && builtins.length layout.outputs > 1 then
        setting "display-profiles" "" "Display profiles" "display-profiles"
      else
        setting "audio-mixer" "" "Audio mixer" "pwvucontrol"
    )
  ];

  power = lib.optionals (profiles.enable or false) [
    (profile "Performance" "performance")
    (profile "Balanced" "balanced")
    (profile "Power saver" "power-saver")
  ];
}
