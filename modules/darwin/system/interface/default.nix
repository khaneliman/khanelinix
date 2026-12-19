{
  config,
  lib,
  ...
}:
let
  inherit (lib) mkIf mkEnableOption;

  cfg = config.khanelinix.system.interface;
  hmCfg = lib.khanelinix.hmUserConfig config;
  userName = config.khanelinix.user.name;

  isLight =
    (
      (hmCfg.khanelinix.theme.tokyonight.enable or false)
      && (hmCfg.khanelinix.theme.tokyonight.variant or "night") == "day"
    )
    || (
      (hmCfg.khanelinix.theme.catppuccin.enable or false)
      && (hmCfg.khanelinix.theme.catppuccin.flavor or "macchiato") == "latte"
    );
  accentHex = lib.removePrefix "#" (hmCfg.khanelinix.theme.active.accent or "#7aa2f7");
  hexChannelFloat =
    offset:
    let
      scaled = builtins.floor (
        ((lib.fromHexString (builtins.substring offset 2 accentHex)) / 255.0) * 100000 + 0.5
      );
      whole = scaled / 100000;
      frac = scaled - (whole * 100000);
    in
    "${toString whole}.${lib.fixedWidthString 5 "0" (toString frac)}";
  appleHighlightColor = "${hexChannelFloat 0} ${hexChannelFloat 2} ${hexChannelFloat 4}";
in
{
  options.khanelinix.system.interface = {
    enable = mkEnableOption "macOS interface";
  };

  config = mkIf cfg.enable {
    khanelinix.home.file = {
      "Pictures/screenshots/.keep".text = "";
    };

    system.defaults = {
      CustomUserPreferences = {
        "com.apple.finder" = {
          DisableAllAnimations = true;
        };

        NSGlobalDomain = {
          AppleAccentColor = 4;
          AppleHighlightColor = appleHighlightColor;
          AppleInterfaceStyleSwitchesAutomatically = false;
          WebKitDeveloperExtras = true;
        }
        // lib.optionalAttrs (!isLight) {
          AppleInterfaceStyle = "Dark";
        };
        "com.apple.Terminal" = {
          # skhd requires Secure Keyboard Entry to be disabled.
          SecureKeyboardEntry = !(hmCfg.services.skhd.enable or false);
        };
      };

      # dock settings
      dock = {
        # auto show and hide dock
        autohide = true;
        # remove delay for showing dock
        autohide-delay = 0.0;
        # how fast is the dock showing animation
        autohide-time-modifier = 1.0;
        mineffect = "scale";
        minimize-to-application = true;
        mouse-over-hilite-stack = true;
        mru-spaces = false;
        orientation = "bottom";
        show-process-indicators = true;
        show-recents = false;
        showhidden = false;
        static-only = false;
        tilesize = 50;

        # Hot corners
        # Possible values:
        #  0: no-op
        #  2: Mission Control
        #  3: Show application windows
        #  4: Desktop
        #  5: Start screen saver
        #  6: Disable screen saver
        #  7: Dashboard
        # 10: Put display to sleep
        # 11: Launchpad
        # 12: Notification Center
        # 13: Lock Screen
        # 14: Quick Notes
        wvous-tl-corner = 2;
        wvous-tr-corner = 12;
        wvous-bl-corner = 14;
        wvous-br-corner = 4;

        persistent-apps =
          let
            hmApps = "/Users/${userName}/Applications/Home Manager Apps";
            hasPkg = p: builtins.any (x: (x.pname or x.name) == p) (hmCfg.home.packages or [ ]);

            systemApps = [
              "/System/Applications/System Settings.app"
              "/System/Applications/App Store.app"
            ];

            socialApps = lib.optionals config.khanelinix.suites.social.enable (
              lib.optional (hmCfg.khanelinix.programs.graphical.apps.caprine.enable or false
              ) "${hmApps}/Caprine.app"
              ++ lib.optional (hasPkg "element-desktop") "${hmApps}/Element.app"
              ++ lib.optional (hasPkg "teams-for-linux") { app = "${hmApps}/teams-for-linux.app"; }
              ++ lib.optional (hmCfg.khanelinix.programs.graphical.apps.vesktop.enable or false
              ) "${hmApps}/Vesktop.app"
              ++ lib.optional (hmCfg.programs.thunderbird.enable or false) {
                app = "${hmApps}/Thunderbird.app";
              }
            );

            communicationApps = [ "/System/Applications/Messages.app" ] ++ socialApps;

            browserApps =
              lib.optional (hmCfg.programs.firefox.enable or false) {
                app =
                  if (hmCfg.programs.firefox.package or null) == null then
                    "/Applications/Firefox Developer Edition.app"
                  else
                    "${hmCfg.programs.firefox.package}/Applications/Firefox${
                      lib.optionalString (
                        hmCfg.programs.firefox.package.pname == "firefox-devedition"
                      ) " Developer Edition"
                    }.app";
              }
              ++ [ "/Applications/Safari.app" ];

            productivityApps =
              lib.optional (config.khanelinix.tools.homebrew.enable && config.khanelinix.suites.business.enable) {
                app = "/Applications/Fantastical.app";
              }
              ++ lib.optional (hmCfg.khanelinix.programs.graphical.apps.obsidian.enable or false
              ) "${hmApps}/Obsidian.app"
              ++ [
                "/System/Applications/Reminders.app"
                "/System/Applications/Notes.app"
              ];

            mediaApps = [
              "/System/Applications/Music.app"
            ]
            ++ lib.optional (config.khanelinix.tools.homebrew.enable && config.khanelinix.suites.video.enable) {
              app = "/Applications/Plex.app";
            };

            devApps = lib.optionals config.khanelinix.suites.development.enable (
              lib.optional (hmCfg.khanelinix.programs.graphical.editors.vscode.enable or false
              ) "${hmApps}/Visual Studio Code.app"
              ++ lib.optional (hasPkg "bruno") "${hmApps}/Bruno.app"
            );

            terminalApps = lib.optional (userName != null) "${hmApps}/kitty.app";

            spacer = {
              spacer = {
                small = true;
              };
            };
          in
          systemApps
          ++ [ spacer ]
          ++ communicationApps
          ++ [ spacer ]
          ++ browserApps
          ++ productivityApps
          ++ [ spacer ]
          ++ mediaApps
          ++ [ spacer ]
          ++ devApps
          ++ lib.optional (devApps != [ ]) spacer
          ++ terminalApps;
      };

      # file viewer settings
      finder = {
        AppleShowAllExtensions = true;
        AppleShowAllFiles = true;
        CreateDesktop = false;
        FXDefaultSearchScope = "SCcf";
        FXEnableExtensionChangeWarning = false;
        # NOTE: Four-letter codes for the other view modes: `icnv`, `clmv`, `glyv`
        FXPreferredViewStyle = "Nlsv";
        QuitMenuItem = true;
        ShowExternalHardDrivesOnDesktop = false;
        ShowHardDrivesOnDesktop = false;
        ShowMountedServersOnDesktop = false;
        ShowPathbar = true;
        ShowRemovableMediaOnDesktop = false;
        ShowStatusBar = false;
        _FXShowPosixPathInTitle = true;
        _FXSortFoldersFirst = true;
      };

      # login window settings
      loginwindow = {
        # disable guest account
        GuestEnabled = false;
      };

      menuExtraClock = {
        ShowAMPM = true;
        ShowDate = 1;
        ShowDayOfWeek = true;
        ShowSeconds = true;
      };

      WindowManager = lib.mkIf config.services.yabai.enable {
        GloballyEnabled = false;
        EnableStandardClickToShowDesktop = false;
        EnableTilingByEdgeDrag = false;
        EnableTopTilingByEdgeDrag = false;
        EnableTilingOptionAccelerator = false;
      };

      NSGlobalDomain = {
        "com.apple.sound.beep.feedback" = 0;
        "com.apple.sound.beep.volume" = 0.0;
        AppleShowAllExtensions = true;
        AppleShowScrollBars = "Automatic";
        AppleSpacesSwitchOnActivate = false;
        NSAutomaticCapitalizationEnabled = false;
        NSAutomaticDashSubstitutionEnabled = false;
        NSAutomaticPeriodSubstitutionEnabled = false;
        NSAutomaticQuoteSubstitutionEnabled = false;
        NSAutomaticSpellingCorrectionEnabled = false;
        NSAutomaticWindowAnimationsEnabled = false;
        _HIHideMenuBar = hmCfg.programs.sketchybar.enable or false;
      };

      screencapture = {
        disable-shadow = true;
        location = lib.mkIf (userName != null) "/Users/${userName}/Pictures/screenshots/";
        type = "png";
      };

      spaces.spans-displays = !config.services.yabai.enable;

      universalaccess = {
        reduceMotion = false;
      };
    };
  };
}
