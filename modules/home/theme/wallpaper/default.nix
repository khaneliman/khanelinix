{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf mkOption types;
  mkOpt =
    type: default: description:
    mkOption { inherit type default description; };
  cfg = config.khanelinix.theme.wallpaper;
  themeCfg = config.khanelinix.theme;
  hasActiveTheme =
    themeCfg.catppuccin.enable
    || themeCfg.nord.enable
    || themeCfg.tokyonight.enable
    || themeCfg.stylix.enable;
  wallpaperFile = lib.khanelinix.theme.wallpaperPath {
    inherit config pkgs;
    name = cfg.primary;
  };
in
{
  options.khanelinix.theme.wallpaper = {
    theme = mkOpt types.str "catppuccin" "Wallpaper theme namespace under wallpapers.";
    primary = mkOpt types.str "flatppuccin_macchiato.png" "Primary wallpaper filename.";
    secondary = mkOpt types.str "cat-sound.png" "Secondary wallpaper filename.";
    lock = mkOpt types.str "flatppuccin_macchiato.png" "Lock screen wallpaper filename.";
    list = mkOpt (types.listOf types.str) [
      "flatppuccin_macchiato.png"
      "cat_pacman.png"
      "cat-sound.png"
    ] "Wallpaper names used for wallpaper lists.";
  };

  config =
    mkIf
      (
        pkgs.stdenv.hostPlatform.isDarwin
        && (pkgs ? khanelinix)
        && (pkgs.khanelinix ? wallpapers)
        && hasActiveTheme
      )
      {
        home.activation.darwinWallpaper = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          if [ -z "''${DRY_RUN:-}" ] && [ -x /usr/bin/osascript ] && [ -e ${lib.escapeShellArg wallpaperFile} ]; then
            /usr/bin/osascript -e 'tell application "System Events" to set picture of every desktop to POSIX file "${wallpaperFile}"' >/dev/null 2>&1 || true
          fi
        '';
      };
}
