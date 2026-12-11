{
  config,
  lib,

  osConfig ? { },
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.programs.terminal.tools.zellij;
in
{
  imports = [
    ./keybinds.nix
    ./layouts/dev.nix
    ./layouts/system.nix
  ];

  options.khanelinix.programs.terminal.tools.zellij = {
    enable = lib.mkEnableOption "zellij";
    resurrect.enable = lib.mkEnableOption "session resurrection support";
  };

  config = lib.mkIf cfg.enable {
    home.shellAliases =
      let
        zns = ''zellij -s "$(basename "$(pwd)")" options --default-cwd "$(pwd)"'';
        zas = ''zellij a "$(basename "$(pwd)")"'';
        zds = ''zellij delete-session "$(basename "$(pwd)")"'';
        zo = /* Bash */ ''
          session_name=$(basename "$(pwd)")

          zellij attach --create "$session_name" options --default-cwd "$(pwd)"
        '';
      in
      {
        inherit
          zas
          zds
          zns
          zo
          ;
      };

    programs.zellij = {
      enable = true;
      package = pkgs.zellij;

      # Zellij configuration
      # See: https://zellij.dev/documentation/
      settings = {
        # clipboard provider
        copy_command =
          if pkgs.stdenv.hostPlatform.isLinux && (osConfig.khanelinix.archetypes.wsl.enable or false) then
            "clip.exe"
          else if pkgs.stdenv.hostPlatform.isLinux then
            "wl-copy"
          else if pkgs.stdenv.hostPlatform.isDarwin then
            "pbcopy"
          else
            "";

        auto_layouts = true;

        default_layout = "dev";
        default_mode = "locked";
        support_kitty_keyboard_protocol = true;

        # Restore profile commands so Nix runtime dependency wrappers run again.
        post_command_discovery_hook = ''
          case "$RESURRECT_COMMAND" in
            /nix/store/*/bin/*)
              printf '%s\n' "''${RESURRECT_COMMAND#*/bin/}"
              ;;
            *)
              printf '%s\n' "$RESURRECT_COMMAND"
              ;;
          esac
        '';

        on_force_close = "quit";
        show_release_notes = false;
        pane_frames = true;

        ui.pane_frames = {
          rounded_corners = true;
          hide_session_name = true;
        };

        # load internal plugins from built-in paths
        plugins = {
          tab-bar.path = "tab-bar";
          status-bar.path = "status-bar";
          strider.path = "strider";
          compact-bar.path = "compact-bar";
        };

        scroll_mode_sync = false;

        theme = lib.mkDefault "catppuccin-macchiato";
        theme_dir = "${config.xdg.configHome}/zellij/themes";
      }
      // lib.optionalAttrs cfg.resurrect.enable {
        pane_viewport_serialization = true;
        scrollback_lines_to_serialize = 1000;
        session_serialization = true;
      };
    };
  };
}
