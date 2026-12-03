{
  config,
  lib,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  cfg = config.khanelinix.theme;
in
{
  options.khanelinix.theme = {
    enable = mkEnableOption "custom theme use for applications";

    name = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "The primary name of the active theme (e.g., 'catppuccin', 'tokyonight').";
    };
  };

  config = mkIf cfg.enable {
    warnings = mkIf (cfg.name == null) [
      "khanelinix.theme is enabled, but no theme name (e.g. catppuccin, tokyonight, nord) is configured. You may have forgotten to enable a concrete theme module."
    ];
  };
}
