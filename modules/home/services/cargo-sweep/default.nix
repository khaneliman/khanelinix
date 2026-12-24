{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.services.cargo-sweep;

  # launchd discards output unless told where to put it.
  launchdLog = "${config.home.homeDirectory}/Library/Logs/cargo-sweep.log";

  sweepCommand = pkgs.writeShellApplication {
    name = "cargo-sweep-projects";
    # cargo-sweep asks cargo where each project keeps its target directory.
    runtimeInputs = [
      pkgs.cargo
      pkgs.cargo-sweep
      pkgs.coreutils
      pkgs.findutils
    ]
    ++ lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.util-linux;
    text = ''
      shopt -s nullglob

      # The sweep goes by file age, so a dependency compiled longer ago is
      # rebuilt on the next build even when it is still in use.
      roots=(${lib.escapeShellArgs cfg.roots})
      for root in "''${roots[@]}"; do
        [ -d "$root" ] || continue
        cargo-sweep sweep --recursive --time ${toString cfg.maxAgeDays} "$@" "$root"
      done

      ${lib.optionalString (cfg.buildDir != null) ''
        # cargo-sweep only inspects target_directory, not Cargo's build.build-dir.
        # Prune idle workspace-path-hash directories under cfg.buildDir by age.
        dry_run=false
        for arg in "$@"; do
          case "$arg" in
            -d | --dry-run) dry_run=true ;;
          esac
        done

        lock_held() {
          local lock
          for lock in "$1"/{,*/,*/*/}.cargo{,-build}-lock; do
            [ -f "$lock" ] || continue
            ${
              if pkgs.stdenv.hostPlatform.isDarwin then
                ''/usr/bin/lockf -s -t 0 "$lock" /usr/bin/true 2>/dev/null || return 0''
              else
                ''flock --nonblock --shared "$lock" true 2>/dev/null || return 0''
            }
          done
          return 1
        }

        build_dir=${lib.escapeShellArg cfg.buildDir}
        if [ -d "$build_dir" ]; then
          for dir in "$build_dir"/*/*; do
            [ -d "$dir" ] || continue
            if [ -n "$(find "$dir" -mtime -${toString cfg.maxAgeDays} -print -quit 2>/dev/null)" ]; then
              continue
            fi
            if lock_held "$dir"; then
              continue
            fi
            size=$(du -sh -- "$dir" | cut -f1)
            if [ "$dry_run" = true ]; then
              printf '[INFO] Would clean stale build-dir %s (%s)\n' "$dir" "$size"
            else
              rm -rf -- "$dir"
              printf '[INFO] Cleaned stale build-dir %s (%s)\n' "$dir" "$size"
            fi
          done
          if [ "$dry_run" = false ]; then
            find "$build_dir" -mindepth 1 -maxdepth 1 -type d -empty -delete 2>/dev/null || true
          fi
        fi
      ''}
    '';
  };
in
{
  options.khanelinix.services.cargo-sweep = {
    enable = lib.mkEnableOption "removal of old Cargo build artifacts";
    roots = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "${config.home.homeDirectory}/github" ];
      description = "Directories searched for Cargo projects.";
    };
    buildDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Scratch directory for Cargo's `build.build-dir` (`<buildDir>/{workspace-path-hash}`).
        When set, writes `~/.cargo/config.toml` and prunes idle workspace build directories by age.
      '';
    };
    maxAgeDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 5;
      description = "Remove Cargo build artifacts older than this many days.";
    };
    frequency = lib.mkOption {
      type = lib.types.str;
      default = "daily";
      description = ''
        How often to sweep Cargo build artifacts.
        ${lib.hm.darwin.intervalDocumentation}
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      (lib.hm.darwin.assertInterval "khanelinix.services.cargo-sweep.frequency" cfg.frequency pkgs)
    ];

    home = {
      packages = [ sweepCommand ];

      file.".cargo/config.toml" = lib.mkIf (cfg.buildDir != null) {
        force = true;
        text = ''
          # Managed by Home Manager (khanelinix.services.cargo-sweep.buildDir).
          [build]
          build-dir = "${cfg.buildDir}/{workspace-path-hash}"
        '';
      };
    };

    systemd.user = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      services.cargo-sweep = {
        Unit.Description = "Remove old Cargo build artifacts";
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe sweepCommand;
        };
      };

      timers.cargo-sweep = {
        Unit.Description = "Remove old Cargo build artifacts ${cfg.frequency}";
        Timer = {
          OnCalendar = cfg.frequency;
          Persistent = true;
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };

    launchd.agents.cargo-sweep = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      enable = true;
      # Deleting build files does not need the Aqua session.
      domain = "user";
      config = {
        ProgramArguments = [ (lib.getExe sweepCommand) ];
        StartCalendarInterval = lib.hm.darwin.mkCalendarInterval cfg.frequency;
        StandardOutPath = launchdLog;
        StandardErrorPath = launchdLog;
      };
    };
  };
}
