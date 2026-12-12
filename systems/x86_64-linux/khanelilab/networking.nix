{ config, lib, ... }:
let
  hostAddress = config.khanelinix.system.networking.hostAddress;
  lanMac = "d8:bb:c1:1c:35:18";
in
{
  khanelinix.system.networking = {
    hostAddress = "192.168.1.10";

    hosts = {
      "127.0.0.1" = [
        "AustinServer"
        "AustinServer.local"
        "austinserver"
        "austinserver.local"
        "khanelilab"
        "khanelilab.local"
      ];
      ${hostAddress} = [
        "AustinServer"
        "AustinServer.local"
        "austinserver"
        "austinserver.local"
        "khanelilab"
        "khanelilab.local"
      ];
    };
  };

  networking = {
    defaultGateway = {
      address = "192.168.1.1";
      interface = "br0";
    };

    bonds.bond0 = {
      driverOptions = {
        miimon = "100";
        mode = "active-backup";
        primary = "lan0";
      };
      interfaces = [
        "lan0"
      ];
    };

    bridges.br0.interfaces = [ "bond0" ];

    # Keep UniFi's existing client identity instead of generating a bridge MAC.
    interfaces.br0.macAddress = lanMac;
    interfaces.br0.ipv4.addresses = [
      {
        address = hostAddress;
        prefixLength = 24;
      }
    ];

    firewall = {
      allowedTCPPorts = [
        80
        443
      ];
      checkReversePath = lib.mkForce "loose";
      # Routed traffic from other networks also arrives on br0.
      extraCommands = "iptables -A nixos-fw -i br0 -s 192.168.1.0/24 -j nixos-fw-accept";
    };
  };

  systemd.network = {
    links."10-lab-lan" = {
      matchConfig.PermanentMACAddress = lanMac;
      linkConfig.Name = "lan0";
    };

    wait-online = {
      enable = true;
      anyInterface = false;
      extraArgs = [
        "--interface=br0"
        "--ipv4"
      ];
    };
  };
}
