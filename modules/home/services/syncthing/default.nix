{
  config,
  lib,

  pkgs,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.khanelinix.services.syncthing;

  # Each machine keeps its own curated MEMORY.local.md: agents rewrite it
  # often and its wording is machine-specific, so sharing it would conflict.
  memoryIgnores = [ "/MEMORY.local.md" ];

  folders = {
    # Knowledge workspace shared with the zk notebook directory
    knowledge = {
      path = "${config.home.homeDirectory}/${config.khanelinix.programs.terminal.tools.zk.notebookDirectory}";
      # Home Manager writes .obsidian on each device, partly as Nix store
      # symlinks that would dangle elsewhere; its workspace state is local.
      ignorePatterns = [ "/.obsidian" ];
    };

    # User agent memory (OKF)
    agent-memory = {
      path = "${config.xdg.dataHome}/okf";
      ignorePatterns = memoryIgnores;
    };

    screenshots = {
      path = "${lib.khanelinix.userDir config "pictures" "Pictures"}/screenshots";
      # .keep links into the Nix store and would dangle on other devices.
      ignorePatterns = [ "/.keep" ];
    };
  }
  // lib.optionalAttrs (config.programs.nh.flake != null) {
    # Project agent memory of the system flake checkout, kept untracked there
    flake-memory = {
      path = "${config.programs.nh.flake}/.okf";
      ignorePatterns = memoryIgnores;
    };
  };
in
{
  options.khanelinix.services.syncthing = {
    enable = mkEnableOption "syncthing";
    keepVersions = mkEnableOption "staggered versioning of every folder, for the always-on hub";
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

      # Share every folder with every declared device.
      settings.folders = lib.mapAttrs (
        _: folder:
        folder
        // {
          devices = lib.attrNames config.services.syncthing.settings.devices;
          ignorePatterns = folder.ignorePatterns ++ [ "(?d).DS_Store" ];
        }
        // lib.optionalAttrs cfg.keepVersions { versioning.type = "staggered"; }
      ) folders;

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
