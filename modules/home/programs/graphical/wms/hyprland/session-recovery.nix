{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.programs.graphical.wms.hyprland;
  hmSystemd = config.wayland.windowManager.hyprland.systemd;

  # After a crash, start-hyprland relaunches with --safe-mode and a recovery
  # config. "Load config" fires config.reloaded, not hyprland.start. Hyprland
  # has already imported its signature into systemd even if services are stale.
  recoverCommand = pkgs.writeShellApplication {
    name = "hyprland-session-recover";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.dbus
      pkgs.gnugrep
      pkgs.systemd
      pkgs.util-linux
    ];
    text = ''
      instance_dir="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE"
      pid=$(head -n 1 "$instance_dir/hyprland.lock")
      grep -qxF -- --safe-mode < <(tr '\0' '\n' < "/proc/$pid/cmdline") || exit 0

      trap 'logger -t hyprland-session-recover -p user.err "Recovery failed ($?): $BASH_COMMAND"' ERR
      # Serialize overlapping reloads. An empty file leaves a failed replay retryable.
      state="$instance_dir/session-recovery"
      exec 9>>"$state"
      flock 9
      [[ ! -s "$state" ]] || exit 0

      ${lib.optionalString hmSystemd.enable ''
        dbus-update-activation-environment --systemd ${lib.escapeShellArgs hmSystemd.variables}
        ${lib.concatStringsSep "\n" hmSystemd.extraCommands}
      ''}
      echo recovered >&9
      exec 9>&-
      ${lib.concatMapStringsSep "\n" (
        command: "bash -c ${lib.escapeShellArg command} &"
      ) cfg.startupCommands}
    '';
  };
in
{
  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    wayland.windowManager.hyprland.settings.on = lib.mkAfter [
      {
        _args = [
          "config.reloaded"
          (lib.generators.mkLuaInline ''
            function()
              hl.exec_cmd(${builtins.toJSON (lib.getExe recoverCommand)})
            end
          '')
        ];
      }
    ];
  };
}
