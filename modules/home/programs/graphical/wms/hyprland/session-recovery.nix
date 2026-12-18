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
  # config. Loading the real config from the safe-mode dialog is a reload, so
  # `hyprland.start` never fires: user services keep the dead instance's
  # signature and startup apps stay closed. Replay the start sequence once per
  # safe-mode instance. Hyprland imports its own signature into systemd at
  # startup, so a stale systemd signature cannot detect this; record the
  # replay in the systemd environment instead.
  recoverCommand = pkgs.writeShellApplication {
    name = "hyprland-session-recover";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.dbus
      pkgs.gnugrep
      pkgs.systemd
    ];
    text = ''
      instance_dir="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE"
      pid=$(head -n 1 "$instance_dir/hyprland.lock")
      grep -qxF -- --safe-mode < <(tr '\0' '\n' < "/proc/$pid/cmdline") || exit 0

      if grep -qxF "HYPRLAND_SESSION_RECOVERED=$HYPRLAND_INSTANCE_SIGNATURE" < <(systemctl --user show-environment); then
        exit 0
      fi
      systemctl --user set-environment "HYPRLAND_SESSION_RECOVERED=$HYPRLAND_INSTANCE_SIGNATURE"

      ${lib.optionalString hmSystemd.enable ''
        dbus-update-activation-environment --systemd ${lib.escapeShellArgs hmSystemd.variables}
        ${lib.concatStringsSep "\n" hmSystemd.extraCommands}
      ''}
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
