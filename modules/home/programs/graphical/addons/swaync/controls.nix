{
  config,
  desktop,
  lib,
  pkgs,
}:
let
  power = map (p: { inherit (p) label mode; }) desktop.power;
  lock = import ../../screenlockers/menu-command.nix { inherit config lib; };
in
pkgs.writeShellApplication {
  name = "swaync-controls";
  runtimeInputs = [
    pkgs.libnotify
    pkgs.python3
    pkgs.systemd
    config.services.swaync.package
  ]
  ++ lib.optional desktop.network.networkManager pkgs.networkmanager;
  runtimeEnv = {
    LC_ALL = "C.UTF-8";
    CAN_LOG_OUT = lib.optionalString config.khanelinix.suites.wlroots.enable "1";
    LOCK_COMMAND = lib.optionalString (
      config.programs.swaylock.enable || config.programs.hyprlock.enable
    ) (toString (pkgs.writeShellScript "swaync-lock" lock));
  };
  text = ''
    export POWER_PROFILES=${lib.escapeShellArg (builtins.toJSON power)}
    exec python3 -I ${./controls.py} "$@"
  '';
}
