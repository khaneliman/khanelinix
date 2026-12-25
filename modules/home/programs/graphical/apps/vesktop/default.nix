{
  config,
  lib,
  pkgs,

  ...
}:
let
  cfg = config.khanelinix.programs.graphical.apps.vesktop;
in
{
  options.khanelinix.programs.graphical.apps.vesktop = {
    enable = lib.mkEnableOption "Vesktop";
  };

  config = lib.mkIf cfg.enable {
    programs.vesktop = {
      # Vesktop/Vencord documentation
      # See: https://vencord.dev/
      enable = true;
      # Vesktop atomically rewrites settings.json on load/unload for runtime
      # values like splashColor and splashBackground, replacing store symlinks.
      mutableSettings = true;
      # Home Manager's vencord.useSystem only overrides the entry in home.packages,
      # not config.programs.vesktop.package that WM autostart modules read.
      package = pkgs.vesktop.override { withSystemVencord = true; };

      settings = {
        discordBranch = "stable";
        # Easier to close and be done with it
        minimizeToTray = false;
        arRPC = true;
        customTitleBar = false;
      };

      vencord = {
        useSystem = true;
        settings = {
          # Can't auto update on nix
          autoUpdate = false;
          autoUpdateNotification = false;

          useQuickCss = true;
          themeLinks = [ ];
          eagerPatches = false;
          enableReactDevtools = true;
          frameless = false;
          transparent = true;
          winCtrlQ = false;
          disableMinSize = true;
          winNativeTitleBar = false;
          plugins = {
            CommandsAPI = {
              enabled = true;
            };
            MessageAccessoriesAPI = {
              enabled = true;
            };
            UserSettingsAPI = {
              enabled = true;
            };
            AlwaysExpandRoles = {
              enabled = true;
            };
            AlwaysTrust = {
              enabled = true;
            };
            BetterSessions = {
              enabled = true;
            };
            CrashHandler = {
              enabled = true;
            };
            FixImagesQuality = {
              enabled = true;
            };
            PlatformIndicators = {
              enabled = true;
            };
            ReplyTimestamp = {
              enabled = true;
            };
            ShowHiddenChannels = {
              enabled = true;
            };
            ShowHiddenThings = {
              enabled = true;
            };
            VencordToolbox = {
              enabled = true;
            };
            WebKeybinds = {
              enabled = true;
            };
            WebScreenShareFixes = {
              enabled = true;
            };
            # Lag inducing on large servers
            # WhoReacted= {
            #     enabled= false
            # };
            YoutubeAdblock = {
              enabled = true;
            };
            BadgeAPI = {
              enabled = true;
            };
            NoTrack = {
              enabled = true;
              disableAnalytics = true;
            };
            Settings = {
              enabled = true;
              settingsLocation = "aboveNitro";
            };
          };
          notifications = {
            timeout = 5000;
            position = "bottom-right";
            useNative = "not-focused";
            logLimit = 50;
          };
        };
      };
    };
  };
}
