{
  config,
  lib,

  ...
}:
let
  inherit (lib.khanelinix) enabled;
  magicDnsSuffix = "taild8431e.ts.net";
in
{
  imports = [
    # TODO: re-enable disk partition module when target layout is finalized
    # ./disks.nix
    ./cloud-mounts.nix
    ./containers.nix
    ./hardware.nix
    ./hermes.nix
    ./images.nix
    ./media.nix
    ./music-assistant.nix
    ./nas.nix
    ./networking.nix
    ./personal-services.nix
    ./reports.nix
    ./secrets.nix
    ./storage.nix
    ./syncthing.nix
    ./tunnel.nix
    ./virtual-machines.nix
    ./workloads.nix
  ];

  khanelinix = {
    nix = enabled;

    hardware = {
      cpu.intel = enabled;
      opengl = enabled;

      storage = {
        enable = true;
        ssdEnable = true;
      };
    };

    services = {
      avahi = enabled;
      openssh = enabled;
      tailscale = {
        enable = true;
        ssh.enable = true;
      };
      hermes-agent = {
        enable = true;
        stateDir = "/mnt/user/appdata/hermes-agent";
        environmentFiles = [ config.sops.secrets."hermes-agent/env".path ];
      };
    };

    security = {
      sudo-rs = enabled;
      sops = {
        enable = true;
        sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
        defaultSopsFile = lib.getFile "secrets/khanelilab/default.yaml";
      };
    };

    system = {
      boot = {
        enable = true;
        secureBoot = true;
      };

      networking = enabled;
      time = enabled;
    };

    suites = {
      common = enabled;
      media-server = {
        enable = true;
        appdataDir = "/mnt/user/appdata";
        cacheAppdataDir = "/mnt/pool/appdata";
        mediaDir = "/mnt/user/data/media";
        dataDir = "/mnt/user/data";
      };
      nas = enabled;
      observability = {
        enable = false;
        cacheAppdataDir = "/mnt/pool/appdata";
      };
      security = {
        enable = true;
        cacheAppdataDir = "/mnt/pool/appdata";
      };
      self-hosted = {
        enable = true;
        appdataDir = "/mnt/user/appdata";
        dataDir = "/mnt/user/data";
      };
    };

    services.home-assistant = {
      enable = false;
      configDir = "/mnt/pool/appdata/home-assistant";
    };

    virtualisation = {
      kvm = {
        enable = true;
        platform = "intel";
      };
    };
  };

  sops.secrets = lib.mkIf config.khanelinix.security.sops.enable {
    "hermes-agent/env" = {
      sopsFile = lib.getFile "secrets/khanelilab/services.yaml";
      key = "hermes-env";
      mode = "0400";
      owner = config.services.hermes-agent.user;
      group = config.services.hermes-agent.group;
      restartUnits = [ "hermes-agent.service" ];
    };

    "hermes-agent/ssh-key" = {
      sopsFile = lib.getFile "secrets/khanelilab/services.yaml";
      key = "hermes-ssh-key";
      mode = "0400";
      owner = config.services.hermes-agent.user;
      group = config.services.hermes-agent.group;
      restartUnits = [ "hermes-agent.service" ];
    };
  };

  home-manager.users.${config.services.hermes-agent.user} = {
    home = {
      username = config.services.hermes-agent.user;
      homeDirectory = config.services.hermes-agent.stateDir;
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
          UserKnownHostsFile = "${config.services.hermes-agent.stateDir}/.ssh/known_hosts";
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

  services.tailscale = {
    useRoutingFeatures = lib.mkForce "none";
    # Omitting the flag would keep any subnet routes saved in tailscaled state.
    extraSetFlags = [ "--advertise-routes=" ];
  };

  system.stateVersion = "26.05";
}
