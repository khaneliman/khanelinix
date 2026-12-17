{
  config,
  lib,
  osConfig ? { },
  pkgs,
}:
let
  python = pkgs.python3.withPackages (ps: [ ps.inotify-simple ]);
  pwDump = lib.getExe' (osConfig.services.pipewire.package or pkgs.pipewire) "pw-dump";
  fuser = lib.getExe' pkgs.psmisc "fuser";
  colors = config.khanelinix.theme.active;
in
{
  "custom/privacy" = {
    exec = "${pwDump} --monitor --raw --no-colors | WAYBAR_THEME_DANGER=${lib.escapeShellArg colors.danger} WAYBAR_THEME_WARNING=${lib.escapeShellArg colors.warning} ${lib.getExe python} ${./privacy.py} ${fuser}";
    return-type = "json";
    escape = false;
    restart-interval = 5;
  };
}
