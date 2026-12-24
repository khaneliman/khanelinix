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
    ];
    text = ''
      # The sweep goes by file age, so a dependency compiled longer ago is
      # rebuilt on the next build even when it is still in use.
      roots=(${lib.escapeShellArgs cfg.roots})
      for root in "''${roots[@]}"; do
        [ -d "$root" ] || continue
        cargo-sweep sweep --recursive --time ${toString cfg.maxAgeDays} "$@" "$root"
      done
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

    home.packages = [ sweepCommand ];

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
