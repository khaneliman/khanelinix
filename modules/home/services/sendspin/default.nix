{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.services.sendspin;
in
{
  options.khanelinix.services.sendspin = {
    enable = lib.mkEnableOption "Sendspin desktop audio player";
    name = lib.mkOption {
      type = lib.types.str;
      description = "Player name shown in Music Assistant.";
    };
  };

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    systemd.user.services.sendspin = {
      Unit = {
        Description = "Sendspin audio player";
        PartOf = [ "graphical-session.target" ];
        After = [ "pipewire-pulse.service" ];
      };
      Service = {
        ExecStart = lib.escapeShellArgs [
          (lib.getExe' pkgs.sendspin "sendspin")
          "daemon"
          "--name"
          cfg.name
          "--url"
          "ws://192.168.1.10:8927/sendspin"
          # Keep Music Assistant volume independent of other desktop audio.
          "--hardware-volume"
          "false"
        ];
        Restart = "always";
        RestartSec = 5;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
