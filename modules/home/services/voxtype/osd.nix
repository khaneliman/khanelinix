{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.services.voxtype;
  colors = config.khanelinix.theme.active;
  toml = pkgs.formats.toml { };

  # Theme colors are opaque hex; the pill body should let the desktop show
  # through a little.
  translucent =
    hex: alpha:
    let
      channel = offset: toString (lib.fromHexString (builtins.substring offset 2 hex));
    in
    "rgba(${channel 1}, ${channel 3}, ${channel 5}, ${alpha})";
in
{
  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    services.voxtype.settings.osd = {
      frontend = "quickshell";
      style = "pill";
      palette = "package";
      position = "top-center";
      # The overlay ignores exclusive zones, so clear Waybar by hand: its
      # 10px top margin, its 56px measured height, and a 10px gap.
      margin_px = 76;
    };

    xdg.configFile = {
      "voxtype/osd/pill/Pill.qml".source = ./osd/Pill.qml;
      "voxtype/osd/pill/voxtype-osd.toml".source = toml.generate "voxtype-osd.toml" {
        name = "pill";
        version = "0.1.0";
        description = "Rounded pill with a status dot, level bars, and a state label.";
        palette = "package";
        layout = "custom";
        qml_entry = "Pill.qml";
        colors = {
          inherit (colors)
            accent
            secondary
            foreground
            muted
            ;
          background = translucent colors.surface "0.85";
          transcribing = colors.tertiary;
        };
      };
    };
  };
}
