{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) mkIf;
  inherit (lib.khanelinix) mkBoolOpt;

  cfg = config.khanelinix.hardware.storage;
in
{
  options.khanelinix.hardware.storage = {
    enable = lib.mkEnableOption "support for extra storage devices";
    ssdEnable = mkBoolOpt true "Whether or not to enable support for SSD storage devices.";
    smartEnable = mkBoolOpt (
      !config.khanelinix.archetypes.vm.enable
    ) "Whether or not to enable SMART drive health monitoring with smartd.";
    nvmeMaxLatencyUs =
      lib.mkOpt lib.types.int 100
        "NVMe power management: allow deeper power states but limit latency. 0 disables power management.";
    disableUsbAutoSuspend = mkBoolOpt false "Disable USB autosuspend to prevent USB device lag.";
  };

  config = mkIf cfg.enable {
    environment.systemPackages =
      with pkgs;
      [
        btrfs-progs
        nfs-utils
        ntfs3g
        nvme-cli
      ]
      ++ lib.optionals cfg.smartEnable [
        pkgs.smartmontools
      ];

    services = {
      fstrim.enable = lib.mkDefault cfg.ssdEnable;
      smartd = {
        enable = lib.mkDefault cfg.smartEnable;
        # Both upstream earlyoom and smartd set services.systembus-notify.enable
        # via mkDefault; align with earlyoom to avoid a priority conflict.
        notifications.systembus-notify.enable = lib.mkDefault (
          config.services.earlyoom.enable && config.services.earlyoom.enableNotifications
        );
      };
    };

    # NVMe power management: allow deeper power states but limit latency
    # Default is 25000us (25ms) - we use 100us for low-latency desktop
    boot.kernelParams =
      lib.optionals cfg.ssdEnable [
        "nvme_core.default_ps_max_latency_us=${toString cfg.nvmeMaxLatencyUs}"
      ]
      ++ lib.optionals cfg.disableUsbAutoSuspend [
        "usbcore.autosuspend=-1"
      ];

    # I/O Scheduler optimization for interactive latency
    hardware.block = {
      # NVMe: 'kyber' for latency-oriented scheduling under mixed workloads
      defaultScheduler = lib.mkDefault "kyber";
      # HDDs and SATA: BFQ provides better interactive latency
      defaultSchedulerRotational = lib.mkDefault "bfq";
      # Per-device overrides: SATA SSDs also benefit from BFQ
      scheduler = {
        "sd[a-z]" = lib.mkDefault "bfq";
      };
    };

    # Storage device tuning via udev
    services.udev.extraRules = lib.concatStringsSep "\n" (
      lib.optionals cfg.ssdEnable [
        # NVMe: Optimize queue depth and read-ahead for low latency
        # Note: udev KERNEL globs are not regex; without excluding partitions
        # this also matches e.g. nvme0n1p1 (and partitions don't always expose
        # queue/* attributes), causing noisy udev-worker errors.
        ''ACTION=="add|change", KERNEL=="nvme[0-9]*n[0-9]*", KERNEL!="*p*", ATTR{queue/nr_requests}="32"''
        ''ACTION=="add|change", KERNEL=="nvme[0-9]*n[0-9]*", KERNEL!="*p*", ATTR{queue/read_ahead_kb}="128"''
        # SATA SSD: Moderate read-ahead, higher queue depth
        ''ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="0", ATTR{queue/read_ahead_kb}="256"''
        ''ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="0", ATTR{queue/nr_requests}="64"''
        # HDD: Higher read-ahead for sequential performance
        ''ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/read_ahead_kb}="1024"''
        ''ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/nr_requests}="256"''
      ]
    );
  };
}
