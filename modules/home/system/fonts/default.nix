{ config, lib, ... }:
let
  inherit (lib) types;
  inherit (lib.khanelinix) mkOpt;
in
{
  imports = [
    (lib.getFile "modules/common/fonts/default.nix")
  ];

  options.khanelinix.system.fonts = {
    enable = lib.mkEnableOption "home-manager font settings";
    default = lib.mkOption {
      type = types.str;
      default = config.khanelinix.fonts.monaspace.families.neon;
      defaultText = lib.literalExpression "config.khanelinix.fonts.monaspace.families.neon";
      description = "Default UI font family name";
    };
    size = mkOpt types.int 13 "Default font size";
  };
}
