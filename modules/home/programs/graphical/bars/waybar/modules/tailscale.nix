{
  config,
  lib,
  osConfig ? { },
  pkgs ? null,
  ...
}:
let
  enabled =
    (osConfig.khanelinix.services.tailscale.enable or false)
    || (osConfig.services.tailscale.enable or false)
    || (config.khanelinix.services.tailscale.enable or false);

  waybarSignal = 9;
  colors = config.khanelinix.theme.active;

  tailscaleHelper = pkgs.writeShellApplication {
    name = "waybar-tailscale-helper";
    runtimeInputs = [
      (osConfig.services.tailscale.package or pkgs.tailscale)
      pkgs.libnotify
      pkgs.procps
      pkgs.wl-clipboard
    ];
    text = ''
      export WAYBAR_TAILSCALE_SIGNAL="${toString waybarSignal}"
      export WAYBAR_THEME_ACCENT="${colors.accent}"
      export WAYBAR_THEME_SECONDARY="${colors.secondary}"
      export WAYBAR_THEME_SUCCESS="${colors.success}"
      export WAYBAR_THEME_WARNING="${colors.warning}"
      export WAYBAR_THEME_DANGER="${colors.danger}"
      export WAYBAR_THEME_MUTED="${colors.muted}"
      exec ${lib.getExe pkgs.python3} ${./tailscale-helper.py} "$@"
    '';
  };
in
{
  inherit enabled;
  package = tailscaleHelper;

  module = {
    "custom/tailscale" = {
      exec = lib.getExe tailscaleHelper;
      return-type = "json";
      format = "{}";
      interval = 15;
      signal = waybarSignal;
      tooltip = true;
      escape = false;
      on-click = "${lib.getExe tailscaleHelper} toggle";
      on-click-right = "${lib.getExe tailscaleHelper} copy-ip";
    };
  };
}
