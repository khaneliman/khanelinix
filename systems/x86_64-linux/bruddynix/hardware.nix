{ pkgs, modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot = {
    blacklistedKernelModules = [ "eeepc_wmi" ];

    # Load NCT6792D Super-I/O sensors before CoolerControl starts instead of
    # relying on a late dynamic modprobe.
    kernelModules = [ "nct6775" ];

    kernelPackages = pkgs.linuxPackages_latest;
    kernel.sysctl."kernel.sysrq" = 1;

    initrd = {
      availableKernelModules = [
        "ahci"
        # "ehci_pci"
        "nvme"
        "sd_mod"
        # "sr_mod"
        "usb_storage"
        "usbhid"
        "xhci_pci"
      ];
    };
  };

  hardware = {
    enableRedistributableFirmware = true;
  };

  # Logitech G703 LIGHTSPEED DPI, polling rate, and onboard profile control.
  services.ratbagd.enable = true;
  environment.systemPackages = [ pkgs.piper ];
}
