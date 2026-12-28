{
  lib,
  pkgs,
  config,

  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.services.ddc;
in
{
  imports = [
    (lib.mkRenamedOptionModule
      [ "khanelinix" "services" "ddccontrol" "enable" ]
      [ "khanelinix" "services" "ddc" "enable" ]
    )
  ];

  options.khanelinix.services.ddc = {
    enable = lib.mkEnableOption "DDC display control";
  };

  config = mkIf cfg.enable {

    environment.systemPackages = with pkgs; [
      ddcui
      ddcutil
    ];

    # `services.ddccontrol` loads the out-of-tree `ddcci` kernel module whose
    # display auto-probing is broken on kernel 6.8+. `hardware.i2c` loads
    # `i2c-dev` with `uaccess` permissions, which is all `ddcutil`/`ddcui` need.
    hardware.i2c.enable = true;
  };
}
