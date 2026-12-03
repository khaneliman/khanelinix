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

  cfg = config.khanelinix.theme.catppuccin;
in
{
  options.khanelinix.theme.catppuccin = {
    enable = mkEnableOption "catppuccin theme for applications";

    accent = mkOption {
      type = types.enum [
        "rosewater"
        "flamingo"
        "pink"
        "mauve"
        "red"
        "maroon"
        "peach"
        "yellow"
        "green"
        "teal"
        "sky"
        "sapphire"
        "blue"
        "lavender"
      ];
      default = "blue";
      description = ''
        An optional theme accent.
      '';
    };

    flavor = mkOption {
      type = types.enum [
        "latte"
        "frappe"
        "macchiato"
        "mocha"
      ];
      default = "macchiato";
      description = ''
        An optional theme flavor.
      '';
    };
  };

  config = mkIf cfg.enable {
    khanelinix.theme = {
      enable = true;
      name = "catppuccin";
    };

    assertions = [
      {
        assertion = !config.khanelinix.theme.nord.enable;
        message = "Nord and Catppuccin themes cannot be enabled at the same time";
      }
      {
        assertion = !config.khanelinix.theme.tokyonight.enable;
        message = "Catppuccin and Tokyonight themes cannot be enabled at the same time";
      }
    ];
  };
}
