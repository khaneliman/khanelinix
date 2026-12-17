{ hostname, lib, ... }:
let
  fleet = import ../systems/fleet-ssh-hosts.nix;

  # Device IDs are public, like SSH host keys. Read one with
  # `syncthing device-id` on that device. khanelilab's identity is
  # pre-generated in secrets/khanelilab/syncthing.yaml.
  devices = {
    khanelilab = "XPJ7OUF-KXSM4PD-ZL667IP-GWSMQ4I-LIV56NH-DNFCW2Q-ZEAW4NZ-UYAOWQX";
    khanelinix = "UWJA3MV-LLDQTCO-4BYWECD-HDPCSSK-D5E44MZ-KJS63H2-FASLR35-FIZB5AN";
  };
  peers = removeAttrs devices [ hostname ];
in
{
  services.syncthing.settings = {
    devices = lib.mapAttrs (name: id: {
      inherit id;
      # Local discovery cannot cross the tailnet; dial it directly when known.
      addresses =
        lib.optional (fleet ? ${name}.tailscaleIp) "tcp://${fleet.${name}.tailscaleIp}:22000"
        ++ [ "dynamic" ];
    }) peers;

    folders.knowledge.devices = lib.attrNames peers;
  };
}
