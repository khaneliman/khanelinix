{
  lib,
  osConfig,
  pkgs,
}:
let
  networkManager = osConfig.networking.networkmanager.enable or false;
  settings =
    extraInputs:
    pkgs.writeShellApplication {
      name = "network-settings";
      runtimeInputs =
        with pkgs;
        [
          iproute2
          python3
          systemd
          zenity
        ]
        ++ extraInputs;
      text = ''
        exec python3 -I ${./network-settings.py} ${
          lib.optionalString (osConfig.services.resolved.enable or false) "--resolved"
        } "$@"
      '';
    };
in
{
  inherit networkManager;
  label = "Network settings";
  inline =
    swaync:
    "${
      lib.getExe (settings [
        swaync
        pkgs.libnotify
      ])
    } inline";
  command =
    if networkManager then
      lib.getExe' pkgs.networkmanagerapplet "nm-connection-editor"
    else
      lib.getExe (settings [ ]);
}
