{
  config,
  lib,

  pkgs,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.khanelinix.services.syncthing;
in
{
  options.khanelinix.services.syncthing = {
    enable = mkEnableOption "syncthing";
  };

  config = mkIf cfg.enable {
    services.syncthing = {
      # Syncthing documentation
      # See: https://docs.syncthing.net/
      enable = true;

      # Keep overrides off so devices and folders added in the web interface,
      # such as a phone, survive activation. A declared folder is still
      # re-posted whole, so share it through settings, not the web interface.
      overrideDevices = false;
      overrideFolders = false;

      # Knowledge workspace shared with the zk notebook directory
      settings.folders.knowledge = {
        path = "${config.home.homeDirectory}/${config.khanelinix.programs.terminal.tools.zk.notebookDirectory}";
        # Home Manager writes .obsidian on each device, partly as Nix store
        # symlinks that would dangle elsewhere; its workspace state is local.
        ignorePatterns = [ "/.obsidian" ];
      };

      tray.enable = pkgs.stdenv.hostPlatform.isLinux && config.khanelinix.suites.desktop.enable;
    };

    systemd.user.services.syncthingtray = lib.mkIf config.services.syncthing.tray.enable {
      Unit = {
        After = lib.mkAfter [ "xdg-desktop-portal.service" ];
        Wants = [ "xdg-desktop-portal.service" ];
      };
    };
  };
}
