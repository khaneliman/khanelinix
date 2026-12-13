{
  config,
  lib,

  ...
}:
let
  cfg = config.khanelinix.suites.development;
  homeCfg = lib.khanelinix.hmUserConfig config;
  acceptXcodeLicense = /* Bash */ ''
    if developerDirectory="$(/usr/bin/xcode-select -p 2>/dev/null)" \
      && [ -x "$developerDirectory/usr/bin/xcodebuild" ]; then
      if ! /usr/bin/xcodebuild -license check >/dev/null 2>&1; then
        echo >&2 "Accepting Xcode license..."
        /usr/bin/xcodebuild -license accept
      fi
    fi
  '';
in
{
  imports = [ ../../../common/suites/development ];

  options.khanelinix.suites.development = {
    containerBackend = lib.mkOption {
      type = lib.types.enum [
        "none"
        "colima"
        "docker-desktop"
      ];
      default = "none";
      description = "Container backend projected into the embedded Home Manager configuration.";
    };
    colima = {
      cpu = lib.mkOption {
        type = lib.types.ints.positive;
        default = 4;
        description = "Number of virtual CPUs assigned to Colima.";
      };
      memory = lib.mkOption {
        type = lib.types.ints.positive;
        default = 8;
        description = "Memory in GiB assigned to Colima.";
      };
      disk = lib.mkOption {
        type = lib.types.ints.positive;
        default = 100;
        description = "Disk capacity in GiB assigned to Colima.";
      };
    };
    developerDirectory = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "/Applications/Xcode.app/Contents/Developer";
      description = "Expected active Xcode developer directory, or null to leave it unmanaged.";
    };
    devToolsSecurity = lib.mkOption {
      type = lib.types.enum [
        "enabled"
        "disabled"
        "ignore"
      ];
      default = "enabled";
      description = "Expected DevToolsSecurity authorization state.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion =
          (homeCfg.khanelinix.suites.development.dockerEnable or false) == (cfg.containerBackend != "none");
        message = "The embedded Home Manager Docker capability must match khanelinix.suites.development.containerBackend.";
      }
    ];

    homebrew = {
      brews = [ "cameroncooke/axe/axe" ];

      casks =
        lib.optionals (cfg.containerBackend == "docker-desktop") [
          "docker-desktop"
        ]
        ++ lib.optional cfg.aiEnable "ollamac";

      masApps = lib.mkIf config.khanelinix.tools.homebrew.masEnable {
        "Patterns" = 429449079;
        "Xcode" = 497799835;
      };
    };

    khanelinix.home.extraOptions.khanelinix.suites.development.dockerEnable = lib.mkDefault (
      cfg.containerBackend != "none"
    );

    # mkOptionDefault adds to the default exclusions instead of replacing them.
    khanelinix.services.time-machine.exclusions = lib.mkOptionDefault (
      # Colima's VM disks are rebuilt from images and change on every run.
      lib.optional (
        cfg.containerBackend == "colima"
      ) "${homeCfg.home.homeDirectory}/${homeCfg.services.colima.colimaHomeDir}/_lima"
      # Local models are large and can be downloaded again.
      ++ lib.optionals cfg.aiEnable (
        map (dir: "${homeCfg.home.homeDirectory}/${dir}") [
          ".exo/models"
          ".lmstudio/models"
          ".ollama/models"
        ]
      )
    );

    # Homebrew checks the active Xcode license before it processes the bundle.
    system.activationScripts.preActivation.text = lib.mkAfter acceptXcodeLicense;

    system.activationScripts.postActivation.text = lib.mkAfter /* Bash */ ''
      echo >&2 "Reconciling Apple developer tool policy..."

      ${lib.optionalString (cfg.developerDirectory != null) ''
        expectedDeveloperDirectory=${lib.escapeShellArg cfg.developerDirectory}
        if [ ! -d "$expectedDeveloperDirectory" ]; then
          echo >&2 "Warning: Expected developer directory does not exist: $expectedDeveloperDirectory"
        elif currentDeveloperDirectory="$(/usr/bin/xcode-select -p 2>/dev/null)"; then
          if [ "$currentDeveloperDirectory" != "$expectedDeveloperDirectory" ]; then
            /usr/bin/xcode-select --switch "$expectedDeveloperDirectory"
          fi
        else
          /usr/bin/xcode-select --switch "$expectedDeveloperDirectory"
        fi
      ''}

      ${acceptXcodeLicense}

      ${lib.optionalString (cfg.devToolsSecurity != "ignore") ''
        expectedDevToolsSecurity=${lib.escapeShellArg cfg.devToolsSecurity}
        if devToolsSecurityOutput="$(LC_ALL=C /usr/sbin/DevToolsSecurity -status 2>&1)"; then
          case "$devToolsSecurityOutput" in
            *"enabled"*) devToolsSecurityState="enabled" ;;
            *"disabled"*) devToolsSecurityState="disabled" ;;
            *) devToolsSecurityState="unknown" ;;
          esac
        else
          devToolsSecurityState="unknown"
        fi

        if [ "$devToolsSecurityState" != "$expectedDevToolsSecurity" ]; then
          case "$expectedDevToolsSecurity" in
            enabled) /usr/sbin/DevToolsSecurity -enable ;;
            disabled) /usr/sbin/DevToolsSecurity -disable ;;
          esac
        fi
      ''}
    '';
  };
}
