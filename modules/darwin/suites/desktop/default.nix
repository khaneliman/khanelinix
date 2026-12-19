{
  config,
  lib,

  pkgs,
  ...
}:
let
  inherit (lib) mkIf mkDefault;
  inherit (lib.khanelinix) enabled;

  cfg = config.khanelinix.suites.desktop;
in
{
  options.khanelinix.suites.desktop = {
    enable = lib.mkEnableOption "common desktop configuration";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      alt-tab-macos
      bartender
      blueutil
      duti
      mole-cleaner
      monitorcontrol
      stats
      switchaudio-osx
      terminal-notifier
    ];

    khanelinix = {
      home.extraOptions = {
        khanelinix.programs.graphical.apps.hammerspoon = mkDefault enabled;
        khanelinix.programs.graphical.apps.raycast = mkDefault enabled;
      };

      services.yabai = mkDefault enabled;

      system = {
        fonts = mkDefault enabled;
        input = mkDefault enabled;
        interface = mkDefault enabled;
      };
    };

    homebrew = {
      brews = [
        "ical-buddy"
      ];
      casks = [
        # 1Password for Mac requires Mozilla's Developer ID code signature;
        # nixpkgs' source-built and wrapped Firefox bundles are ad-hoc signed.
        "firefox@developer-edition"
        "gpg-suite"
        "hammerspoon"
        "launchcontrol"
        # Raycast's privileged updater rewrites even read-only app bundles, so
        # a nixpkgs copy is replaced by newer releases and then downgraded on
        # the next switch, which breaks databases those releases migrated.
        "raycast"
        "sf-symbols"
      ];

      taps = [
        {
          name = "beeftornado/rmtree";
          trusted = true;
        }
      ];

      masApps = mkIf config.khanelinix.tools.homebrew.masEnable {
        "AmorphousMemoryMark" = 1495719766;
        "AutoMounter" = 1160435653;
        "Dark Reader for Safari" = 1438243180;
        "Disk Speed Test" = 425264550;
        "Microsoft Remote Desktop" = 1295203466;
        "PopClip" = 445189367;
        "TestFlight" = 899247664;
        "WiFi Explorer" = 494803304;
      };
    };
  };
}
