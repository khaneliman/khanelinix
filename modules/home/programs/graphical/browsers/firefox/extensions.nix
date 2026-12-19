{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.khanelinix) mkOpt;

  cfg = config.khanelinix.programs.graphical.browsers.firefox;
  extensionPackages = cfg.extensions.packages ++ cfg.extensions.extraPackages;
  globalExtensions = map (package: {
    inherit package;
    settings.updates_disabled = true;
  }) extensionPackages;

  # Not packaged in pkgs.firefox-addons, so the AMO release is pinned here.
  vodUnmuterForTwitch = pkgs.firefox-addons.buildFirefoxXpiAddon {
    pname = "vod-unmuter-for-twitch";
    version = "1.0.1";
    addonId = "twitch-vod-unmuter@extension";
    url = "https://addons.mozilla.org/firefox/downloads/file/5150643/vod_unmuter_for_twitch-1.0.1.xpi";
    sha256 = "87e2fac2231688d7d6ba437a5c4df995c6ce69ac0df756f22b8e8dcfe5af5208";
    meta = {
      homepage = "https://addons.mozilla.org/firefox/addon/vod-unmuter-for-twitch/";
      description = "Replaces muted segments in Twitch VODs with their unmuted versions while they are still on Twitch's servers";
      license = lib.licenses.mpl20;
      mozPermissions = [
        "webRequest"
        "webRequestBlocking"
        "storage"
        "*://*.twitch.tv/*"
        "*://*.ttvnw.net/*"
        "*://*.cloudfront.net/*"
        "*://player.twitch.tv/*"
      ];
      platforms = lib.platforms.all;
    };
  };

  userAgentSwitcherId = pkgs.firefox-addons.user-agent-string-switcher.addonId;
  firefoxPackageVersion =
    if config.programs.firefox.package != null then
      config.programs.firefox.package.version
    else
      pkgs.firefox-devedition.version;
  firefoxVersion = "${lib.versions.major firefoxPackageVersion}.0";
in
{
  options.khanelinix.programs.graphical.browsers.firefox = {
    extensions = {
      installMethod = mkOpt (lib.types.enum [
        "profile"
        "policy"
      ]) "profile" "How to install Firefox extensions.";

      packages = mkOpt (with lib.types; listOf package) (with pkgs.firefox-addons; [
        angular-devtools
        auto-tab-discard
        bitwarden
        # NOTE: annoying new page and permissions
        # bypass-paywalls-clean
        darkreader
        firefox-color
        firenvim
        # Replaced with tampermonkey script
        # frankerfacez
        gitako-github-file-tree
        github-file-icons
        github-issue-link-status
        multi-account-containers
        onepassword-password-manager
        react-devtools
        reduxdevtools
        refined-github
        sponsorblock
        stylus
        tampermonkey
        ublock-origin
        user-agent-string-switcher
        vodUnmuterForTwitch
      ]) "Extensions to install";

      extraPackages = mkOpt (with lib.types; listOf package) [ ] "Additional extensions to install.";

      settings = mkOpt (with lib.types; attrsOf anything) {
      } "Settings to apply to the extensions.";

      policy = {
        installationMode = mkOpt (lib.types.enum [
          "force_installed"
          "normal_installed"
        ]) "force_installed" "Firefox ExtensionSettings installation mode.";
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion =
              cfg.extensions.installMethod != "policy"
              || cfg.extensions.policy.installationMode == "force_installed";
            message = "Firefox native globalExtensions only supports force_installed policy installs.";
          }
        ];

        programs.firefox.profiles.${config.khanelinix.user.name}.extensions = {
          inherit (cfg.extensions) settings;
          force = cfg.extensions.settings != { };
        };
      }

      (lib.mkIf (cfg.extensions.installMethod == "profile") {
        programs.firefox.profiles.${config.khanelinix.user.name}.extensions = {
          packages = extensionPackages;
        };
      })

      (lib.mkIf (cfg.extensions.installMethod == "policy") {
        programs.firefox.globalExtensions = globalExtensions;
      })

      # Scope the Windows user-agent spoof to Microsoft work domains on every
      # platform so it never leaks globally. The extension copies this managed
      # JSON into its preferences at every startup.
      (lib.mkIf (lib.any (package: (package.addonId or null) == userAgentSwitcherId) extensionPackages) {
        programs.firefox.policies."3rdparty".Extensions.${userAgentSwitcherId}.json = builtins.toJSON {
          "json-guid" = "khanelinix";
          "json-forced" = true;
          mode = "whitelist";
          ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:${firefoxVersion}) Gecko/20100101 Firefox/${firefoxVersion}";
          # Each entry matches its host and subdomains; wildcards add nothing.
          # Background requests are spoofed only when started by a listed
          # page, so app origins are listed for their token refreshes.
          whitelist = [
            # Entra ID and Microsoft account sign-in
            "microsoftonline.com"
            "login.microsoft.com"
            "login.windows.net"
            "login.live.com"
            "microsoftazuread-sso.com"
            # Microsoft 365 web apps
            "cloud.microsoft"
            "office.com"
            "office365.com"
            "sharepoint.com"
            "teams.microsoft.com"
          ];
        };
      })
    ]
  );
}
