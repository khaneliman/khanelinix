{
  config,
  lib,
  ...
}:
let
  magicDnsSuffix = "taild8431e.ts.net";
  cfg = config.services.hermes-agent;
in
{
  khanelinix.services.hermes-agent = {
    enable = true;
    environmentFiles = [ config.sops.secrets."hermes-agent/env".path ];
  };

  sops.secrets = lib.mkIf config.khanelinix.security.sops.enable {
    "hermes-agent/env" = {
      sopsFile = lib.getFile "secrets/khanelilab/services.yaml";
      key = "hermes-env";
      mode = "0400";
      owner = cfg.user;
      inherit (cfg) group;
      restartUnits = [ "hermes-agent.service" ];
    };

    "hermes-agent/ssh-key" = {
      sopsFile = lib.getFile "secrets/khanelilab/services.yaml";
      key = "hermes-ssh-key";
      mode = "0400";
      owner = cfg.user;
      inherit (cfg) group;
      restartUnits = [ "hermes-agent.service" ];
    };
  };

  home-manager.users.${cfg.user} = {
    home = {
      username = cfg.user;
      homeDirectory = cfg.stateDir;
      stateVersion = config.system.stateVersion;
    };

    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;

      settings = {
        "*" = {
          AddKeysToAgent = false;
          ForwardAgent = false;
          ServerAliveInterval = 30;
          ServerAliveCountMax = 2;
          StreamLocalBindUnlink = true;
          ConnectTimeout = 5;
          UserKnownHostsFile = "${cfg.stateDir}/.ssh/known_hosts";
        };

        "khanelinix khanelinix-ts" = {
          HostName = "khanelinix.${magicDnsSuffix}";
          User = config.khanelinix.user.name;
          Port = 22;
          IdentityFile = config.sops.secrets."hermes-agent/ssh-key".path;
          IdentitiesOnly = true;
          BatchMode = true;
          StrictHostKeyChecking = "yes";
        };

        "khanelimac khanelimac-ts" = {
          HostName = "khanelimac.${magicDnsSuffix}";
          User = config.khanelinix.user.name;
          Port = 22;
          IdentityFile = config.sops.secrets."hermes-agent/ssh-key".path;
          IdentitiesOnly = true;
          BatchMode = true;
          StrictHostKeyChecking = "yes";
        };
      };
    };
  };

  # The upstream unit manages stateDir/.hermes. AustinServer has a flat
  # HERMES_HOME, so retain its files and settings without an activation rewrite.
  services.hermes-agent = {
    enable = lib.mkForce false;
    user = "media";
    group = "users";
    createUser = false;
  };
  users.users.media = {
    home = cfg.stateDir;
    linger = true;
  };
  environment.systemPackages = [ cfg.package ];

  systemd.services.hermes-agent = {
    description = "Hermes gateway with AustinServer state";
    wantedBy = [ "multi-user.target" ];
    requires = [ "user@99.service" ];
    after = [
      "network-online.target"
      "user@99.service"
    ];
    wants = [ "network-online.target" ];
    unitConfig = {
      RequiresMountsFor = [ cfg.stateDir ];
      AssertPathExists = "${cfg.stateDir}/config.yaml";
    };
    path = cfg.extraPackages;
    environment = {
      HOME = cfg.stateDir;
      HERMES_HOME = cfg.stateDir;
      XDG_RUNTIME_DIR = "/run/user/99";
      DBUS_SESSION_BUS_ADDRESS = "unix:path=/run/user/99/bus";
    };
    serviceConfig = {
      User = cfg.user;
      Group = cfg.group;
      WorkingDirectory = cfg.workingDirectory;
      EnvironmentFile = cfg.environmentFiles;
      ExecStart = "${cfg.package}/bin/hermes gateway";
      Restart = "always";
      RestartSec = 5;
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ReadWritePaths = [ cfg.stateDir ];
      BindPaths = [ "${cfg.stateDir}:/opt/data" ];
      PrivateTmp = true;
      UMask = "0007";
    };
  };
}
