{
  lib,
  osConfig ? { },
  pkgs,
}:
let
  python = pkgs.python3.withPackages (ps: [ ps.inotify-simple ]);
  pwDump = lib.getExe' (osConfig.services.pipewire.package or pkgs.pipewire) "pw-dump";
  fuser = lib.getExe' pkgs.psmisc "fuser";
in
{
  "custom/privacy" = {
    exec = "${pwDump} --monitor --raw --no-colors | ${lib.getExe python} ${./privacy.py} ${fuser}";
    return-type = "json";
    restart-interval = 5;
  };
}
