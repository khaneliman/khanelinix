{
  inputs,
  lib,
  ...
}:
let
  inherit (lib.khanelinix) enabled;
in
{
  imports = [
    # TODO: re-enable disk partition module when target layout is finalized
    # ./disks.nix
    ./cloud-mounts.nix
    ./containers.nix
    ./hardware.nix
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
  ]
  ++ lib.optional (inputs ? hermes-agent.nixosModules.default) ./hermes.nix;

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
      hermes-agent.stateDir = "/mnt/user/appdata/hermes-agent";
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

  services.tailscale = {
    useRoutingFeatures = lib.mkForce "none";
    # Omitting the flag would keep any subnet routes saved in tailscaled state.
    extraSetFlags = [ "--advertise-routes=" ];
  };

  system.stateVersion = "26.05";
}
