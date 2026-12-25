{
  config,
  lib,

  ...
}:
let
  inherit (lib) mkIf mkForce;

  cfg = config.khanelinix.system.networking;
in
{
  config = mkIf (cfg.enable && cfg.dns == "systemd-resolved") {
    networking = {
      networkmanager.dns = "systemd-resolved";
      resolvconf.enable = false;
    };

    services.dnsmasq.enable = mkForce false;
    services.resolved = {
      enable = true;

      settings = {
        Resolve = {
          # this is necessary to get tailscale picking up your headscale instance
          # and allows you to ping connected hosts by hostname
          Domains = [ "~." ];
          DNSOverTLS = "opportunistic";
          FallbackDNS = [
            "1.1.1.1"
            "1.0.0.1"
          ];
        }
        // lib.optionalAttrs config.services.avahi.enable {
          # Avahi stays the responder. Nix resolves hosts through files and
          # dns alone, skipping nss-mdns, so resolved has to answer .local
          # names for the fleet's LAN caches to resolve.
          MulticastDNS = "resolve";
        };
      };
    };
  };
}
