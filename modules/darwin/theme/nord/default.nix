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

  cfg = config.khanelinix.theme.nord;
in
{
  options.khanelinix.theme.nord = {
    enable = mkEnableOption "Nord theme for applications";

    variant = mkOption {
      type = types.enum [
        "default"
        "darker"
        "bluish"
        "polar"
      ];
      default = "default";
      description = "Nordic theme variant to use.";
    };
  };

  config = mkIf cfg.enable {
    khanelinix.theme = {
      enable = true;
      name = "nord";
    };

    assertions = [
      {
        assertion = !config.khanelinix.theme.catppuccin.enable;
        message = "Nord and Catppuccin themes cannot be enabled at the same time";
      }
      {
        assertion = !config.khanelinix.theme.tokyonight.enable;
        message = "Nord and Tokyonight themes cannot be enabled at the same time";
      }
    ];
  };
}
