{
  config,
  lib,

  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.khanelinix.programs.graphical.apps.zathura;
in
{
  options.khanelinix.programs.graphical.apps.zathura = {
    enable = mkEnableOption "zathura";
  };

  config = mkIf cfg.enable {
    programs.zathura = {
      # Zathura documentation
      # See: https://pwmt.org/projects/zathura/documentation/
      enable = true;

      options = {
        adjust-open = "best-fit";
        font = "${config.khanelinix.fonts.monaspace.families.neon} 14";
        pages-per-row = "1";
        # recolor-lightcolor = "rgba(0,0,0,0)";
        scroll-full-overlap = "0.01";
        scroll-page-aware = "true";
        scroll-step = "100";
        selection-clipboard = "clipboard";
        selection-notification = true;
        zoom-min = "10";
      };
    };
  };
}
