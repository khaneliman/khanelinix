{
  config,
  lib,

  ...
}:
let
  inherit (lib.khanelinix) enabled;
in
{
  imports = [ ../../identity.nix ];
  khanelinix = {
    user = {
      enable = true;
      name = "khaneliman";
    };

    programs = {
      terminal = {
        tools = {
          git = enabled;
          ssh = enabled;
        };
      };
    };

    services = {
      rclone = {
        enable = true;
        configFile = "/mnt/pool/appdata/rclone/rclone.conf";
        cacheDir = "/mnt/pool/vfs";
        initialConfigFile = "/run/secrets/rclone/config";
        mounts = {
          dropbox.mountPoint = "/mnt/disks/dropbox";
          googledrive.mountPoint = "/mnt/disks/googledrive";
          googlephotos.mountPoint = "/mnt/disks/googlephotos";
          onedrive.mountPoint = "/mnt/disks/onedrive";
        };
      };

      sops = {
        enable = true;
        defaultSopsFile = lib.getFile "secrets/khaneliman/default.yaml";
        sshKeyPaths = [ "${config.home.homeDirectory}/.ssh/id_ed25519" ];
      };

      # Always-on hub. Peers keep no history, so it keeps old versions of
      # changed and deleted files.
      syncthing = {
        enable = true;
        keepVersions = true;
      };
    };

    system = {
      xdg = enabled;
    };

    suites = {
      common = enabled;
      networking = enabled;
    };
  };

  services.syncthing = {
    cert = "/run/secrets/syncthing/cert";
    key = "/run/secrets/syncthing/key";
  };

  sops.secrets = lib.mkIf config.khanelinix.services.sops.enable {
    nix = {
      sopsFile = lib.getFile "secrets/khaneliman/default.yaml";
      path = "${config.home.homeDirectory}/.config/nix/nix.conf";
    };
  };

  home.stateVersion = "26.05";
}
