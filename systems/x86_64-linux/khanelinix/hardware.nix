{
  lib,
  pkgs,
  modulesPath,

  ...
}:
let
  inherit (lib.khanelinix) enabled;
in
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  ##
  # Desktop VM config
  ##
  boot = {
    binfmt.emulatedSystems = [
      "aarch64-linux"
      "riscv64-linux"
    ];

    blacklistedKernelModules = [
      "eeepc_wmi"
    ];

    # Load NCT6798D Super-I/O sensors before CoolerControl starts instead of
    # relying on a late dynamic modprobe.
    kernelModules = [
      "nct6775"
    ];

    # consoleLogLevel = 0;

    kernelPackages = pkgs.linuxPackages_zen;
    kernel.sysctl."kernel.sysrq" = 1;

    initrd = {
      availableKernelModules = [
        "nvme"
        "xhci_pci"
        "ehci_pci"
        "ahci"
        "usb_storage"
        "usbhid"
        "sd_mod"
        "sr_mod"
      ];
      # verbose = false;
    };
  };

  hardware = {
    display = {
      outputs = {
        "DP-3" = {
          mode = "3840x2160@60";
        };
      };
    };
    enableRedistributableFirmware = true;
  };

  powerManagement.cpuFreqGovernor = "powersave";

  # SP5100 TCO hardware watchdog: recover automatically from the recurring
  # hard freeze during reboot/shutdown instead of hanging until power-cycled.
  systemd.settings.Manager = {
    RuntimeWatchdogSec = "2min";
    RebootWatchdogSec = "2min";
  };

  khanelinix = {
    hardware = {
      audio = {
        enable = true;
      };
      bluetooth = enabled;
      cpu.amd = enabled;
      gpu = {
        amd = {
          enable = true;
          enableRocmSupport = true;
          enableNvtop = true;
        };
      };
      opengl = enabled;

      rgb = {
        openrgb.enable = true;
      };

      storage = {
        enable = true;

        btrfs = {
          enable = true;
          autoScrub = true;
          # dedupe = true;

          dedupeFilesystems = [
            "nixos"
            "BtrProductive"
          ];

          scrubMounts = [
            "/"
            "/mnt/kvm"
            "/mnt/steam"
          ];
        };

        ssdEnable = true;
        nvmeMaxLatencyUs = 0;
        disableUsbAutoSuspend = true;
      };

      tpm = enabled;

      ups = {
        enable = true;
        name = "cyberpower";
        description = "CyberPower CP1500AVR";
      };

      yubikey = enabled;
    };

    virtualisation.kvm = {
      enable = true;
      desktopEnable = true;
      platform = "amd";
    };
  };

  # Logitech G502 Lightspeed DPI, polling rate, and onboard profile control.
  services.ratbagd.enable = true;
  environment.systemPackages = [ pkgs.piper ];

  # Tune CPU with nix
  # Currently 5950x
  nix.settings = {
    cores = 6;
    max-jobs = 4;
  };

}
