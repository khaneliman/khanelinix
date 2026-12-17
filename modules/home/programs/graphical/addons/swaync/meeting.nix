{
  config,
  lib,
  pkgs,
  ...
}:
let
  client = lib.getExe' config.services.swaync.package "swaync-client";
  hold = pkgs.writeShellScript "hold-meeting" ''
    set -eu
    ${client} -sw --inhibitor-add meeting
    # systemd-inhibit clears NOTIFY_SOCKET in its child.
    NOTIFY_SOCKET="$1" ${lib.getExe' pkgs.systemd "systemd-notify"} --ready
    exec ${lib.getExe' pkgs.coreutils "sleep"} infinity
  '';
in
{
  config = lib.mkIf (config.services.swaync.enable && config.khanelinix.suites.wlroots.enable) {
    # The service owns both inhibitors, not the launcher or the audio dialog.
    systemd.user.services.meeting-mode = {
      Unit = {
        Description = "Keep displays awake and silence notification popups";
        PartOf = [ config.wayland.systemd.target ];
        BindsTo = [ "swaync.service" ];
        After = [ "swaync.service" ];
      };
      Service = {
        Type = "notify";
        NotifyAccess = "all";
        ExecStart = "${lib.getExe' pkgs.systemd "systemd-inhibit"} --what=idle --who=Meeting '--why=Keep displays awake' ${hold} \${NOTIFY_SOCKET}";
        ExecStopPost = "-${client} -sw --inhibitor-remove meeting";
      };
    };

    home.packages = [
      (pkgs.writeShellApplication {
        name = "meeting-mode";
        runtimeInputs = [
          pkgs.systemd
          pkgs.libnotify
        ];
        text = builtins.readFile ./meeting-mode.sh;
      })
    ];
  };
}
