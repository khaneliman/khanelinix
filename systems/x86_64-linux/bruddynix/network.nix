{ config, pkgs, ... }:
let
  enablePciWakeupChain = pkgs.writeShellScript "enable-pci-wakeup-chain" ''
    d="$1"
    while d="''${d%/*}"; [ -n "$d" ] && [ -w "$d/power/wakeup" ]; do
      echo enabled > "$d/power/wakeup"
    done
  '';
in
{
  # FIXME: breaks internet access for some reason
  # networking = {
  #   nameservers = lib.mkForce [
  #     # Cloudflare for families
  #     "1.1.1.3"
  #     "1.0.0.3"
  #     "2606:4700:4700::1113"
  #     "2606:4700:4700::1003"
  #   ];
  # };

  environment.systemPackages = [ pkgs.iw ];

  # NetworkManager.conf [connection] requires numeric flag masks (8 = 0x8 = magic packet).
  networking.networkmanager.connectionConfig."wifi.wake-on-wlan" = 8;

  # Allow the Intel AX200 (iwlwifi) and its PCIe switch bridges to assert
  # PME wakeup during S3 suspend.
  services.udev.extraRules = ''
    ACTION=="add|bind|change", SUBSYSTEM=="pci", DRIVER=="iwlwifi", ATTR{power/wakeup}="enabled", RUN+="${enablePciWakeupChain} /sys$devpath"
  '';

  systemd = {
    network.networks = {
      "30-network-defaults-wired" = {
        matchConfig.Name = "en* | eth* | usb*";
        DHCP = "ipv4";
        networkConfig = {
          # Enable if `mdns` is not handled by avahi
          MulticastDNS = !config.services.avahi.enable;
        };
      };
    };
  };
}
