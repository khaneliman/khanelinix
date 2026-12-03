{
  config,
  lib,
  pkgs,
  ...
}:
let
  khanelinixRepoPath = "${config.home.homeDirectory}/khanelinix";
  trustedProjects = [
    "home-manager"
    "khanelivim"
    "nixpkgs"
    "nixvim"
    "Austin-Horstman"
    "neotest-nix"
  ]
  ++ lib.optional pkgs.stdenv.hostPlatform.isLinux "waybar";
in
{
  khanelinix = {
    environments.home-network = {
      serverHostname = lib.mkDefault "austinserver.taild8431e.ts.net";
      serverLocalHostname = lib.mkDefault "austinserver.local";
    };
    programs = {
      terminal.tools = {
        antigravity-cli = {
          trustedPaths = lib.mkDefault [ khanelinixRepoPath ];
          trustedProjects = lib.mkDefault trustedProjects;
        };
        codex = {
          trustedPaths = lib.mkDefault [ khanelinixRepoPath ];
          trustedProjects = lib.mkDefault (trustedProjects ++ [ "midnight-scavenger" ]);
        };
        sesh = {
          pinnedPaths = lib.mkDefault { khanelinix = khanelinixRepoPath; };
          pinnedProjects = lib.mkDefault (
            [
              "khanelivim"
              "nixpkgs"
              "home-manager"
              "nixvim"
            ]
            ++ lib.optional pkgs.stdenv.hostPlatform.isLinux "waybar"
          );
        };
      };
      graphical.apps.thunderbird.extraCalendarAccounts = lib.mkOptionDefault {
        "Milwaukee Bucks" = {
          url = "https://apidata.googleusercontent.com/caldav/v2/jeb1pn12iqgftnq21ae2qjljetlr43cv%40import.calendar.google.com/events/";
          type = "caldav";
          color = "#05491C";
        };
        "US Holidays" = {
          url = "https://apidata.googleusercontent.com/caldav/v2/cln2stbjc4hmgrrcd5i62ua0ctp6utbg5pr2sor1dhimsp31e8n6errfctm6abj3dtmg%40virtual/events/";
          type = "caldav";
          color = "#92cfe1";
        };
        "Green Bay Packers" = {
          url = "https://sports.yahoo.com/nfl/teams/gnb/ical.ics";
          type = "http";
          color = "#F9BC12";
        };
      };
    };
  };
  home.shellAliases.ghrck = lib.mkIf (
    config.programs.gh.enable && config.khanelinix.programs.terminal.tools.git.enable
  ) "gh repo clone khaneliman/";
}
