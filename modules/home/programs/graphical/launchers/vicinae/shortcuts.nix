{
  config,
  lib,
  pkgs,
}:
let
  inherit (config.khanelinix.programs.graphical) wms;
  inherit (config.wayland.windowManager) sway hyprland niri;

  # The empty mode holds shortcuts available outside a mode or submap.
  bindings = lib.filterAttrs (name: _: wms.${name}.enable) {
    sway = {
      "" = sway.config.keybindings;
    }
    // sway.config.modes;
    hyprland = lib.mapAttrs (_: scope: map (bind: bind._args) (scope.settings.bind or [ ])) (
      { "" = hyprland; } // hyprland.submaps
    );
    niri."" = niri.settings.binds;
  };
  index = pkgs.writeText "desktop-shortcuts.json" (
    builtins.toJSON {
      inherit bindings;
      levels = lib.mapAttrs' (_: key: lib.nameValuePair "desktop-level ${key.action}" key.description) (
        import ../../wms/level-keys.nix
      );
    }
  );
in
pkgs.writeShellScriptBin "desktop-shortcuts" ''
  exec ${lib.getExe pkgs.python3} -I ${./shortcuts.py} ${./window-actions.py} ${index}
''
