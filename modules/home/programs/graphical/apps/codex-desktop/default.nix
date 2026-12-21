{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;

  cfg = config.khanelinix.programs.graphical.apps.codex-desktop;
  codexPackage =
    if config.programs.codex.package == null then pkgs.codex else config.programs.codex.package;
  codexHome = config.home.sessionVariables.CODEX_HOME or "${config.home.homeDirectory}/.codex";
  codexDesktopEnvironment = pkgs.writeShellApplication {
    name = "codex-desktop-environment";
    text = ''
      /bin/launchctl setenv CODEX_HOME ${lib.escapeShellArg codexHome}
      /bin/launchctl setenv CODEX_CLI_PATH ${lib.escapeShellArg (lib.getExe codexPackage)}
    '';
  };
  waylandSupport = config.khanelinix.programs.graphical.addons.electron-support.enable or false;
in
{
  options.khanelinix.programs.graphical.apps.codex-desktop = {
    enable = mkEnableOption "Codex desktop integration";
  };

  config = lib.mkMerge [
    (mkIf cfg.enable {

      # Upstream module selects the feature set that its CI builds and pushes
      # to Cachix. Behavior settings flow through `programs.codex.settings`,
      # which the desktop app shares with the CLI.
      programs.codexDesktopLinux = lib.optionalAttrs isLinux {
        enable = true;
        # Bake the patched CLI into the launcher and its desktop entry so
        # graphical starts use it without relying on a session variable.
        cliPackage = codexPackage;
        linuxFeatures = [
          "appshots"
          "node-repl-reaper"
          "persistent-status-panel"
          # Recursive repository watches on broad thread roots such as $HOME
          # froze the Electron main thread on sidebar hover.
          "shallow-repository-watches"
        ];
      };

      programs.codex.settings.desktop = {
        appearanceDiffMarkerStyle = "color";
        ambient-suggestions-enabled = true;
        conversationDetailMode = "STEPS_COMMANDS";
        enabled-reasoning-efforts = [
          "low"
          "medium"
          "high"
          "xhigh"
          "ultra"
          "max"
        ];
        followUpQueueMode = "steer";
        "git-always-force-push" = false;
        "git-branch-prefix" = "";
        "notifications-turn-mode" = "always";
        reviewDelivery = "inline";
        usePointerCursors = false;
      };

      home.sessionVariables = lib.mkMerge [
        # The launcher posts a daily anonymous launch count; keep telemetry
        # off here as for every other tool.
        (mkIf isLinux {
          CODEX_LINUX_DISABLE_USAGE_REPORTING = "1";
        })
        # Keep GPU compositing enabled on native Wayland. The Linux launcher
        # otherwise adds --disable-gpu-compositing as a compatibility fallback.
        (mkIf waylandSupport {
          CODEX_LINUX_RENDERING_MODE = "wayland-gpu";
        })
      ];

      # Codex's durable SSH app-server daemon resolves its executable through
      # this fixed installer path. Keep that path on the Nix-managed CLI so a
      # dropped Remote Control websocket can restart without an orphan server.
      # TODO: Upstream a daemon executable override for package-managed installs,
      # then remove this standalone-layout compatibility link.
      xdg.configFile."codex/packages/standalone/current/codex" = lib.mkIf isLinux {
        source = lib.getExe codexPackage;
      };

      # Codex Desktop writes its running /nix/store cua_node and CODEX_CLI_PATH
      # into mutable plugin manifests and config.toml. Re-sync them on switch so
      # CLI and T3 Code Codex sessions survive Nix GC without reopening the GUI.
      # TODO: Upstream to codex-desktop-linux's Home Manager module.
      home.activation.codexDesktopCuaNodePaths = lib.mkIf isLinux (
        lib.hm.dag.entryAfter [ "writeBoundary" "installPackages" "codexMutableSettings" ] ''
          run ${lib.getExe pkgs.python3} -I ${./sync-cua-node-paths.py} \
            --codex-home ${lib.escapeShellArg codexHome} \
            --codex-desktop-bin ${lib.escapeShellArg "${config.home.profileDirectory}/bin/codex-desktop"} \
            --codex-cli ${lib.escapeShellArg (lib.getExe codexPackage)}
        ''
      );

      # The launcher reads its own flags file instead of the generic
      # electron-flags.conf and only seeds a commented template when the file is
      # missing, so owning it declaratively is safe.
      xdg.configFile."codex-desktop/electron-flags.conf" = mkIf waylandSupport {
        text = ''
          --wayland
          --enable-features=WaylandWindowDecorations
          --enable-wayland-ime
          --wayland-text-input-version=1
        '';
      };

      launchd.agents.codex-desktop-environment = lib.mkIf isDarwin {
        enable = true;
        config = {
          ProgramArguments = [ (lib.getExe codexDesktopEnvironment) ];
          RunAtLoad = true;
        };
      };
    })

    # Dock apps inherit launchd's environment instead of Home Manager's shell
    # startup files. Mirror CODEX_HOME and point the app at the patched CLI so
    # an explicit V1 setting wins over V2 model metadata. Restart the app after
    # activation to inherit these values.
    (mkIf isDarwin {
      home.activation.codexDesktopEnvironment = lib.hm.dag.entryAfter [ "writeBoundary" ] (
        if cfg.enable then
          ''
            run ${lib.getExe codexDesktopEnvironment}
          ''
        else
          ''
            run /bin/launchctl unsetenv CODEX_HOME
            run /bin/launchctl unsetenv CODEX_CLI_PATH
          ''
      );
    })
  ];
}
