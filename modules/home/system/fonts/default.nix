{
  config,
  lib,
  pkgs,
  ...
}:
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

  config = lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && config.fonts.fontconfig.enable) {
    # Keep user Fontconfig entries on the stable profile symlink instead of
    # ${config.home.path}, whose store hash changes on every switch and breaks
    # font validation in long-lived processes.
    fonts.fontconfig.configFile.fonts.settings =
      let
        mkInclude = path: {
          "@ignore_missing" = "yes";
          "#text" = path;
        };
      in
      lib.mkForce {
        description = "Add fonts in the Nix user profile";
        include = map mkInclude [
          "${config.home.profileDirectory}/etc/fonts/conf.d"
          "${config.home.profileDirectory}/etc/fonts/fonts.conf"
        ];
        dir = [
          "${config.home.profileDirectory}/lib/X11/fonts"
          "${config.home.profileDirectory}/share/fonts"
        ];
      };
  };
}
