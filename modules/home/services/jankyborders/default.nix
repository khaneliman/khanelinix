{
  config,
  lib,
  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.services.jankyborders;
in
{
  options.khanelinix.services.jankyborders = {
    enable = lib.khanelinix.mkBoolOpt false "Whether to enable jankyborders in the desktop environment.";
  };

  config = mkIf cfg.enable {
    khanelinix.system.tcc.stableBinaries.borders.source =
      lib.getExe config.services.jankyborders.package;

    launchd.agents.jankyborders.config = {
      ProgramArguments = lib.mkForce [
        config.khanelinix.system.tcc.stableBinaries.borders.path
      ];
      # Without its TCC grant, borders exits at once and prompts on every launch.
      ThrottleInterval = 60;
    };

    services.jankyborders = {
      # Jankyborders documentation
      # See: https://github.com/FelixKratz/JankyBorders
      enable = true;

      settings = {
        style = "round";
        width = 6.0;
        hidpi = "off";
        # AeroSpace modifies window state, so use AX-backed focus resolution
        # for better border/focus consistency.
        ax_focus = "on";
        active_color = "0xff${lib.removePrefix "#" (config.khanelinix.theme.active.accent or "#7aa2f7")}";
        inactive_color = "0xff${lib.removePrefix "#" (config.khanelinix.theme.active.border or "#394b70")}";
        # FIXME: broken atm
        # background_color = "0x302c2e34";
      };
    };
  };
}
