{
  config,
  lib,
  inputs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    types
    ;
  inherit (lib.khanelinix) mkOpt;

  cfg = config.khanelinix.theme.stylix;
in
{
  options.khanelinix.theme.stylix = {
    enable = mkEnableOption "stylix theme for applications";
    theme = mkOpt types.str "catppuccin-macchiato" "base16 theme file name";
  };

  config = mkIf cfg.enable {
    stylix = {
      enable = true;
      enableReleaseChecks = false;
      base16Scheme = "${inputs.stylix.inputs.tinted-schemes}/base16/${cfg.theme}.yaml";
      targets.jankyborders.enable = false;
    };
  };
}
