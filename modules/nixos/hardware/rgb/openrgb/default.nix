{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) types mkIf mkOption;
  inherit (lib.khanelinix) mkOpt;

  cfg = config.khanelinix.hardware.rgb.openrgb;
  openlinkhubCfg = config.khanelinix.services.openlinkhub;
  useOpenLinkHubBridge = openlinkhubCfg.enable && openlinkhubCfg.openrgb.enable;
  basePackage = pkgs.openrgb-with-all-plugins;

  wrappedOpenrgbBin = pkgs.writeShellScript "openrgb" ''
    for arg in "$@"; do
      case "$arg" in
        --server|--client)
          exec ${lib.getExe basePackage} "$@"
          ;;
      esac
    done
    exec ${lib.getExe basePackage} --client "127.0.0.1:${toString openlinkhubCfg.openrgb.port}" "$@"
  '';

  # Automatically attach client invocations (GUI, launcher, autostart, CLI) to
  # OpenLinkHub's OpenRGB bridge port while leaving `--server` and explicit
  # `--client` calls untouched.
  wrappedPackage = pkgs.symlinkJoin {
    name = "openrgb-with-openlinkhub-bridge";
    paths = [ basePackage ];
    postBuild = ''
      rm "$out/bin/openrgb"
      ln -s "${wrappedOpenrgbBin}" "$out/bin/openrgb"
    '';
    meta = basePackage.meta // {
      mainProgram = "openrgb";
    };
  };
in
{
  options.khanelinix.hardware.rgb.openrgb = with types; {
    enable = lib.mkEnableOption "support for rgb controls";
    motherboard = mkOption {
      type = types.nullOr (
        types.enum [
          "amd"
          "intel"
        ]
      );
      default = "amd";
      description = "CPU family of motherboard. Allows for addition motherboard i2c support.";
    };
    openRGBConfig = mkOpt (nullOr path) null "The openrgb file to create.";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      i2c-tools
    ];

    khanelinix.home.configFile = {
      # Avoid the filename `OpenRGB.desktop`, which OpenRGB's GUI deletes or
      # overwrites on startup based on its internal AutoStart setting.
      "autostart/openrgb-client.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=OpenRGB
        Comment=OpenRGB SDK Client
        Icon=org.openrgb.OpenRGB
        Exec=openrgb --startminimized
        StartupNotify=false
        Terminal=false
        Categories=Utility;
      '';
    }
    // lib.optionalAttrs (cfg.openRGBConfig != null) {
      "OpenRGB/sizes.ors".source = cfg.openRGBConfig + "/sizes.ors";
      "OpenRGB/Default.orp".source = cfg.openRGBConfig + "/Default.orp";
    };

    services.hardware.openrgb = {
      # OpenRGB documentation
      # See: https://openrgb.org/
      enable = true;
      package = if useOpenLinkHubBridge then wrappedPackage else basePackage;

      inherit (cfg) motherboard;
    };
  };
}
