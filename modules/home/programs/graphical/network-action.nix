{
  lib,
  osConfig,
  pkgs,
}:
let
  settings = pkgs.writeShellApplication {
    name = "network-settings";
    runtimeInputs = with pkgs; [
      iproute2
      python3
      systemd
      zenity
    ];
    text = ''
      exec python3 -I ${./network-settings.py} ${
        lib.optionalString (osConfig.services.resolved.enable or false) "--resolved"
      }
    '';
  };
in
{
  label = "Network settings";
  command =
    if osConfig.networking.networkmanager.enable or false then
      lib.getExe' pkgs.networkmanagerapplet "nm-connection-editor"
    else
      lib.getExe settings;
}
