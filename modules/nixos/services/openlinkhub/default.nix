{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.services.openlinkhub;
  olhDir = "${cfg.package}/opt/OpenLinkHub";

  # OpenLinkHub expects read-only web/static assets and a writable database
  # directory in its working directory. Refresh asset symlinks on startup and
  # seed any new database files without clobbering user profiles.
  syncState = pkgs.writeShellScript "openlinkhub-sync-state" ''
    set -euo pipefail
    state_dir="/var/lib/openlinkhub"
    ${lib.getExe' pkgs.coreutils "ln"} -sfn "${olhDir}/static" "$state_dir/static"
    ${lib.getExe' pkgs.coreutils "ln"} -sfn "${olhDir}/web" "$state_dir/web"
    ${lib.getExe' pkgs.coreutils "mkdir"} -p "$state_dir/database"
    ${lib.getExe' pkgs.coreutils "cp"} -r --update=none --no-preserve=mode "${olhDir}/database/." "$state_dir/database/"
    ${lib.getExe' pkgs.coreutils "chmod"} -R u+w "$state_dir/database"
    if [ -f "$state_dir/config.json" ]; then
      ${lib.getExe pkgs.jq} \
        --argjson enabled ${lib.boolToString cfg.openrgb.enable} \
        --argjson port ${toString cfg.openrgb.port} \
        '.enableOpenRGBTargetServer = $enabled | .openRGBPort = $port' \
        "$state_dir/config.json" > "$state_dir/config.json.tmp"
      ${lib.getExe' pkgs.coreutils "mv"} "$state_dir/config.json.tmp" "$state_dir/config.json"
    fi
    for profile in "$state_dir"/database/profiles/*.json; do
      [ -f "$profile" ] || continue
      if ${lib.getExe pkgs.jq} -e 'has("OpenRGBIntegration")' "$profile" >/dev/null 2>&1; then
        ${lib.getExe pkgs.jq} \
          --argjson enabled ${lib.boolToString cfg.openrgb.enable} \
          '.OpenRGBIntegration = $enabled' \
          "$profile" > "$profile.tmp"
        ${lib.getExe' pkgs.coreutils "mv"} "$profile.tmp" "$profile"
      fi
    done
  '';

  # Prevent openrgb.service from directly probing the Commander CORE over USB
  # when OpenLinkHub owns it and exposes its LEDs via the OpenRGB bridge.
  excludeCommanderCore = pkgs.writeShellScript "openrgb-exclude-commander-core" ''
    set -euo pipefail
    cfg_file="/var/lib/OpenRGB/OpenRGB.json"
    if [ -f "$cfg_file" ]; then
      ${lib.getExe pkgs.jq} \
        '.Detectors.detectors["Corsair Commander Core"] = false' \
        "$cfg_file" > "$cfg_file.tmp"
    else
      ${lib.getExe pkgs.jq} -n \
        '{ Detectors: { detectors: { "Corsair Commander Core": false } } }' \
        > "$cfg_file.tmp"
    fi
    ${lib.getExe' pkgs.coreutils "mv"} "$cfg_file.tmp" "$cfg_file"
  '';
in
{
  options.khanelinix.services.openlinkhub = {
    enable = lib.mkEnableOption "OpenLinkHub daemon for Corsair hubs and AIOs";
    package = lib.mkPackageOption pkgs "openlinkhub" { };
    openrgb = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = config.services.hardware.openrgb.enable;
        defaultText = lib.literalExpression "config.services.hardware.openrgb.enable";
        description = "Expose OpenLinkHub devices via its built-in OpenRGB target server.";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 6743;
        description = "TCP port for OpenLinkHub's OpenRGB target server.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services.udev.packages = [ cfg.package ];

    users = {
      users.openlinkhub = {
        isSystemUser = true;
        group = "openlinkhub";
        description = "OpenLinkHub daemon user";
      };
      groups.openlinkhub = { };
    };

    systemd.services = {
      openlinkhub = {
        description = "OpenLinkHub Corsair device daemon";
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" ];
        path = [ pkgs.pciutils ];

        serviceConfig = {
          Type = "simple";
          User = "openlinkhub";
          Group = "openlinkhub";
          StateDirectory = "openlinkhub";
          WorkingDirectory = "/var/lib/openlinkhub";
          ExecStartPre = syncState;
          ExecStart = lib.getExe cfg.package;
          Restart = "on-failure";
          RestartSec = 5;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectHome = true;
          ProtectSystem = "strict";
        };
      };

      openrgb = lib.mkIf (cfg.openrgb.enable && config.services.hardware.openrgb.enable) {
        serviceConfig.ExecStartPre = [ excludeCommanderCore ];
      };
    };
  };
}
