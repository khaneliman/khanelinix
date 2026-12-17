{ config, lib, ... }:
let
  # Pre-generated so peers can declare this hub before its first start.
  secret = key: {
    sopsFile = lib.getFile "secrets/khanelilab/syncthing.yaml";
    inherit key;
    owner = config.khanelinix.user.name;
  };
in
{
  sops.secrets = {
    "syncthing/cert" = secret "cert";
    "syncthing/key" = secret "key";
  };
}
