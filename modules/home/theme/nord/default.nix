{
  config,
  lib,
  pkgs,
  options,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkDefault
    mkIf
    mkOption
    types
    ;

  cfg = config.khanelinix.theme.nord;
  palette = import ./colors.nix;
  t3codeTheme = import ../t3code.nix {
    inherit config lib pkgs;
    appearance = "dark";
    id = "khanelinix-nord";
    name = "Nord";
    # Nord's style guide assigns nord8 to primary UI accents, nord9 to
    # secondary ones, and nord1 to floating popups.
    accent = palette.palette.nord8.hex;
    accentForeground = palette.palette.nord0.hex;
    border = palette.palette.nord3.hex;
    canvas = palette.palette.nord0.hex;
    chrome = palette.palette.nord0.hex;
    error = palette.palette.nord11.hex;
    highlight = palette.palette.nord3.hex;
    # nord11 misses 4.5:1 on every Nord background; fills keep nord11.
    overrides.errorForeground = palette.readable.red;
    secondary = palette.palette.nord9.hex;
    statusForeground = palette.palette.nord0.hex;
    success = palette.palette.nord14.hex;
    surface = palette.palette.nord1.hex;
    surfaceOverlay = palette.palette.nord1.hex;
    surfaceRaised = palette.palette.nord2.hex;
    text = palette.palette.nord6.hex;
    textMuted = palette.palette.nord4.hex;
    warning = palette.palette.nord13.hex;
  };
  thunderbirdAddon = pkgs.stdenvNoCC.mkDerivation {
    pname = "thunderbird-addon-nord-theme";
    version = "1.0";

    src = pkgs.fetchurl {
      url = "https://addons.thunderbird.net/thunderbird/downloads/file/1019997/nord_theme-1.0-tb.xpi";
      sha256 = "sha256-3cL4HFekqpwQbPK9uBM3NZxw1hDxnB1uTIAVjbdi2K4=";
    };

    dontUnpack = true;

    installPhase = ''
      runHook preInstall

      install -D "$src" "$out/share/mozilla/extensions/{ec8030f7-c20a-464f-9b0e-13a3a9e97384}/nord.theme@example.com.xpi"

      runHook postInstall
    '';
  };
  stylixAvailable = options ? stylix;
in
{
  imports = [
    ./apps.nix
    ./gtk.nix
    ./oh-my-posh.nix
    ./qt.nix
  ];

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
      description = "Nordic theme variant to use for GTK and Qt.";
    };
  };

  config = mkIf cfg.enable (
    lib.mkMerge [
      {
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

        khanelinix = {
          theme = {
            active = {
              accent = palette.palette.nord8.hex;
              accentForeground = palette.palette.nord0.hex;
              background = palette.palette.nord0.hex;
              border = palette.palette.nord3.hex;
              danger = palette.readable.red;
              foreground = palette.palette.nord6.hex;
              muted = palette.palette.nord4.hex;
              inherit (palette.readable) orange;
              # Nord has no pink, so pink repeats the purple that backs tertiary.
              pink = palette.readable.purple;
              secondary = palette.palette.nord7.hex;
              shadow = palette.palette.nord0.hex;
              # Nord has no readable foreground dimmer than nord4.
              subtle = palette.palette.nord4.hex;
              success = palette.palette.nord14.hex;
              surface = palette.palette.nord1.hex;
              surfaceRaised = palette.palette.nord2.hex;
              tertiary = palette.readable.purple;
              warning = palette.palette.nord13.hex;
            };
            wallpaper = {
              theme = mkDefault "nord";
              primary = mkDefault "arctic-landscape.png";
              secondary = mkDefault "Abstract-Nord.png";
              lock = mkDefault "Abstract-Nord.png";
              list = mkDefault [
                "Abstract-Nord.png"
                "BirdNord.png"
                "Minimal-Nord.png"
                "arctic-landscape.png"
                "chemical_nord.png"
                "ign-0001.png"
                "ign-0011.png"
                "nixos.png"
              ];
            };
            stylix = {
              enable = mkDefault true;
              theme = "nord";

              cursor = {
                name = "Nordzy-cursors";
                package = pkgs.nordzy-cursor-theme;
                size = 32;
              };

              icon = {
                name = "Nordzy-dark";
                package = pkgs.nordzy-icon-theme;
              };
            };
          };
          programs = {
            graphical = {
              browsers = {
                firefox.extensions.extraPackages =
                  mkIf config.khanelinix.programs.graphical.browsers.firefox.enable
                    [ pkgs.firefox-addons.kristofferhagen-nord-theme ];
              };
              apps.thunderbird.theme = {
                enable = true;
                isDark = true;
                colors = {
                  bg = palette.palette.nord0.hex;
                  surface = palette.palette.nord1.hex;
                  surfaceAlt = palette.palette.nord2.hex;
                  fg = palette.palette.nord6.hex;
                  accent = palette.palette.nord8.hex;
                  accentSoft = palette.palette.nord7.hex;
                  accentFg = palette.palette.nord0.hex;
                  border = palette.palette.nord3.hex;
                };
              };
            };
          };
        };

        programs = {
          # Codex bundles the nord syntax theme upstream.
          codex.settings = {
            tui.theme = "nord";
            desktop = {
              appearanceTheme = "dark";
              appearanceDarkCodeThemeId = "nord";
              appearanceDarkChromeTheme = {
                surface = palette.palette.nord0.hex;
                ink = palette.palette.nord6.hex;
                accent = palette.palette.nord8.hex;
                contrast = 45;
                fonts = { };
                opaqueWindows = false;
                semanticColors = {
                  diffAdded = palette.palette.nord14.hex;
                  diffRemoved = palette.readable.red;
                  skill = palette.readable.purple;
                };
              };
            };
          };

          thunderbird.profiles.${config.khanelinix.user.name} =
            mkIf config.khanelinix.programs.graphical.apps.thunderbird.enable
              {
                extensions = [ thunderbirdAddon ];
                settings."extensions.autoDisableScopes" = 0;
              };
        };

        home = {
          activation.t3codeTheme = t3codeTheme;

          pointerCursor = mkIf pkgs.stdenv.hostPlatform.isLinux {
            enable = true;
            inherit (config.khanelinix.theme.gtk.cursor) name package size;
          };

          sessionVariables = mkIf pkgs.stdenv.hostPlatform.isLinux {
            CURSOR_THEME = config.khanelinix.theme.gtk.cursor.name;
          };
        };
      }

      (lib.optionalAttrs stylixAvailable {
        stylix.image = lib.khanelinix.theme.wallpaperPath {
          inherit config pkgs;
          name = config.khanelinix.theme.wallpaper.primary;
        };
      })
    ]
  );
}
