{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.programs.graphical.wms.hyprland;

  # Hyprland opens log files without O_APPEND, so st_size stays large after
  # copytruncate; hourly + minsize prevents repeated rotations on every run.
  logrotateCommand = pkgs.writeShellApplication {
    name = "hyprland-logrotate";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.logrotate
      pkgs.zstd
    ];
    text = ''
      runtime_dir="''${XDG_RUNTIME_DIR-}"
      if [ -z "$runtime_dir" ] || [ ! -d "$runtime_dir/hypr" ]; then
        exit 0
      fi

      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/hyprland"
      mkdir -p "$state_dir"

      cat > "$state_dir/logrotate.conf" <<EOF
      "$runtime_dir/hypr/*/hyprland.log" "$runtime_dir/hypr/*/hyprlandd.log" {
        hourly
        minsize 1M
        rotate 4
        copytruncate
        missingok
        notifempty
        nomail
        compress
        compresscmd ${lib.getExe pkgs.zstd}
        compressoptions -10
        compressext .zst
        uncompresscmd ${lib.getExe' pkgs.zstd "unzstd"}
      }
      EOF

      exec logrotate -s "$state_dir/logrotate.state" "$state_dir/logrotate.conf"
    '';
  };
in
{
  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    systemd.user = {
      # Expire rotated logs and orphaned hyprpicker SHM pools while keeping
      # live Hyprland sockets, lockfiles, and active logs across long sessions.
      tmpfiles.rules = [
        "e %t/hypr - - - 1d"
        "x %t/hypr/*/*.sock"
        "x %t/hypr/*/hyprland.lock"
        "x %t/hypr/*/hyprland.log"
        "x %t/hypr/*/hyprlandd.log"
        "r %t/.hyprpicker_* - - - 1h"
      ];

      services.hyprland-logrotate = {
        Unit.Description = "Rotate Hyprland logs with logrotate";
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe logrotateCommand;
          Nice = 19;
          IOSchedulingClass = "idle";
        };
      };

      timers.hyprland-logrotate = {
        Unit.Description = "Rotate Hyprland logs hourly";
        Timer = {
          OnCalendar = "hourly";
          Persistent = false;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  };
}
