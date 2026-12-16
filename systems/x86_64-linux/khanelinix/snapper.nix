{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.users.users.${config.khanelinix.user.name}) home;
  timeline = {
    TIMELINE_CREATE = true;
    TIMELINE_CLEANUP = true;
    # Ranges let cleanup trim older history when less than 20% is free.
    FREE_LIMIT = 0.2;
    TIMELINE_LIMIT_HOURLY = "2-6";
    TIMELINE_LIMIT_DAILY = "2-7";
    TIMELINE_LIMIT_MONTHLY = 0;
    TIMELINE_LIMIT_YEARLY = 0;
  };
  configs = {
    documents = timeline // {
      SUBVOLUME = "${home}/Documents";
    };
    pictures = timeline // {
      SUBVOLUME = "${home}/Pictures";
      TIMELINE_LIMIT_WEEKLY = "0-4";
    };
  };
  mounts = map (cfg: cfg.SUBVOLUME) (builtins.attrValues configs);
  mountGuard = {
    RequiresMountsFor = mounts;
    # A masked data mount would otherwise expose a directory on the system disk.
    AssertPathIsMountPoint = mounts;
  };
in
{
  khanelinix.services.snapper = {
    enable = true;
    inherit configs;
  };

  services.snapper.cleanupInterval = "1h";

  systemd.services = {
    snapper-timeline.unitConfig = mountGuard;
    snapper-cleanup.unitConfig = mountGuard;
    snapperd = {
      unitConfig = mountGuard;
      path = [
        pkgs.btrfs-progs
        pkgs.util-linux
      ];
      # NixOS writes the configs but does not provision the nested subvolumes.
      preStart = lib.concatMapStringsSep "\n" (
        mount:
        let
          inherit (config.fileSystems.${mount}) device options;
          subvol = lib.removePrefix "subvol=" (
            lib.findFirst (lib.hasPrefix "subvol=") (throw "No subvolume configured for ${mount}") options
          );
        in
        ''
          cd ${lib.escapeShellArg mount}
          # Filtering by device alone can match a hidden mount underneath another disk.
          device=$(realpath -e ${lib.escapeShellArg device})
          mounted=$(findmnt --mountpoint . --canonicalize --nofsroot -nro SOURCE,FSTYPE,FSROOT)
          if [ "$mounted" != "$device "${lib.escapeShellArg "btrfs /${subvol}"} ]; then
            echo "Unexpected Snapper mount at $PWD: $mounted" >&2
            exit 1
          fi
          test ! -L .snapshots
          if test -e .snapshots; then
            btrfs subvolume show .snapshots >/dev/null
          else
            umask 077
            btrfs subvolume create .snapshots
          fi
        ''
      ) mounts;
    };
  };
}
