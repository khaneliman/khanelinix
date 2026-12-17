{
  config,
  hostname,
  lib,
  ...
}:
let
  fleet = import ../systems/fleet-ssh-hosts.nix;

  # Device IDs are public, like SSH host keys. Read one with
  # `syncthing device-id` on that device. `host` is its tailnet address.
  devices = {
    # Home server hub. AustinServer runs it as the Unraid `syncthing` Compose
    # stack until khanelilab takes over the same identity, which is kept in
    # secrets/khanelilab/syncthing.yaml.
    khanelilab = {
      id = "XPJ7OUF-KXSM4PD-ZL667IP-GWSMQ4I-LIV56NH-DNFCW2Q-ZEAW4NZ-UYAOWQX";
      host = config.khanelinix.environments.home-network.serverHostname;
    };
    khanelinix = {
      id = "UWJA3MV-LLDQTCO-4BYWECD-HDPCSSK-D5E44MZ-KJS63H2-FASLR35-FIZB5AN";
      host = fleet.khanelinix.tailscaleIp;
    };
    khanelimac = {
      id = "7DXTP7P-YIBZCL5-R4CNQJD-CPJSESE-PW4FU7F-UUU3DHY-ADSW5XI-M7JFBQH";
      host = fleet.khanelimac.tailscaleIp;
    };
  };
  peers = removeAttrs devices [ hostname ];
in
{
  services.syncthing.settings = {
    devices = lib.mapAttrs (_: device: {
      inherit (device) id;
      # Local discovery cannot cross the tailnet, so dial it directly.
      addresses = lib.optional (device ? host) "tcp://${device.host}:22000" ++ [ "dynamic" ];
    }) peers;

    folders.knowledge.devices = lib.attrNames peers;
  };
}
