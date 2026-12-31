{
  config,
  lib,
  pkgs,
}:
let
  annotator = if config.khanelinix.programs.graphical.addons.satty.enable then "satty" else "swappy";
  regionTool = if config.programs.hyprshot.enable then "hyprshot" else "grimblast";
in
pkgs.writeShellApplication {
  name = "desktop-capture";
  runtimeInputs =
    with pkgs;
    [
      coreutils
      grim
      jq
      libnotify
      slurp
      wl-clipboard
      (config.programs.${annotator}.package or pkgs.${annotator})
    ]
    ++ lib.optional config.wayland.windowManager.hyprland.enable (
      config.programs.${regionTool}.package or pkgs.${regionTool}
    );
  runtimeEnv = {
    CAPTURE_DIR = "${lib.khanelinix.userDir config "pictures" "Pictures"}/screenshots";
    CAPTURE_ANNOTATOR = annotator;
    CAPTURE_HYPRLAND = regionTool;
  };
  text = builtins.readFile ./scripts/desktop-capture.sh;
}
