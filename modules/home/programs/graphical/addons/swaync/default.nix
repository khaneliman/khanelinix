{
  config,
  lib,
  osConfig ? { },
  pkgs,

  ...
}:
let
  inherit (lib) mkIf;
  inherit (pkgs.stdenv.hostPlatform) isLinux;

  cfg = config.khanelinix.programs.graphical.addons.swaync;

  settings = import ./settings.nix {
    inherit
      config
      lib
      osConfig
      pkgs
      ;
  };

  swaync = config.services.swaync;
  keyboard = swaync.settings.widget-config."backlight#KB";
  withoutKeyboard = (pkgs.formats.json { }).generate "swaync-no-keyboard.json" (
    swaync.settings // { widgets = lib.remove "backlight#KB" swaync.settings.widgets; }
  );
  # SwayNC logs a critical error at every open if a configured LED is absent.
  start = pkgs.writeShellScript "start-swaync" ''
    if [[ -r ${lib.escapeShellArg "/sys/class/${keyboard.subsystem}/${keyboard.device}/brightness"} ]]; then
      exec ${lib.getExe swaync.package}
    fi
    exec ${lib.getExe swaync.package} --config ${withoutKeyboard}
  '';
in
{
  imports = [ ./meeting.nix ];

  options.khanelinix.programs.graphical.addons.swaync = {
    enable = lib.mkEnableOption "swaync in the desktop environment";
  };

  config = lib.mkMerge [
    (mkIf cfg.enable {
      assertions = [
        {
          assertion = isLinux;
          message = "SwayNC is only available on linux";
        }
      ];
    })
    (mkIf (cfg.enable && isLinux) {
      services.swaync = {
        enable = true;
        inherit settings;
        style = lib.mkDefault (import ./style.nix { inherit config; });
      };

      systemd.user.services.swaync.Service = {
        ExecStart = lib.mkForce "${start}";
        # The recorder and session actions use the active compositor's tools and wayland-session-stop.
        Environment = "PATH=/run/wrappers/bin:${config.home.profileDirectory}/bin:/run/current-system/sw/bin";
      };
    })
  ];
}
