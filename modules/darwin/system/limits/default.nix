{
  config,
  lib,

  ...
}:
let
  cfg = config.khanelinix.system.limits;
in
{
  options.khanelinix.system.limits = {
    enable = lib.mkEnableOption "Darwin kernel open-file blast-radius limits";

    maxFiles = lib.mkOption {
      type = lib.types.ints.positive;
      default = 1048576;
      description = ''
        System-wide open-file ceiling (`kern.maxfiles`). XNU allocates
        `fileglob`/`fileproc` entries lazily, so raising this ceiling carries
        zero upfront memory cost while keeping headroom for `launchd` and
        `watchdogd`.
      '';
    };

    maxFilesPerProc = lib.mkOption {
      type = lib.types.ints.positive;
      default = 65536;
      description = ''
        Per-process open-file cap (`kern.maxfilesperproc`). Keep this well
        below both `kern.maxfiles` and `kern.maxvnodes` (263,168 on Apple
        Silicon) so a leaking process fails locally with EMFILE instead of
        starving the OS with ENFILE and triggering a watchdog panic.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.maxFiles >= cfg.maxFilesPerProc * 4;
        message = "khanelinix.system.limits.maxFiles must be at least 4x maxFilesPerProc to isolate per-process FD leaks from ENFILE";
      }
    ];

    # XNU's 64 GiB boot scaler sets kern.maxfiles=491520 and
    # kern.maxfilesperproc=245760 (93% of kern.maxvnodes=263168) with no
    # root/watchdogd reserve. Setting both via a base-OS LaunchDaemon applies
    # early at boot and immediately on darwin-rebuild switch.
    launchd.daemons.system-limits.serviceConfig = {
      ProgramArguments = [
        "/usr/sbin/sysctl"
        "-w"
        "kern.maxfiles=${toString cfg.maxFiles}"
        "kern.maxfilesperproc=${toString cfg.maxFilesPerProc}"
      ];
      RunAtLoad = true;
      KeepAlive = false;
    };
  };
}
