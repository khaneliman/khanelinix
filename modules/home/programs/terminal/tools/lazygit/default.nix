{
  config,
  lib,

  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.programs.terminal.tools.lazygit;
in
{
  options.khanelinix.programs.terminal.tools.lazygit = {
    enable = lib.mkEnableOption "lazygit";
  };

  config = mkIf cfg.enable {
    programs.lazygit = {
      enable = true;

      # Lazygit configuration
      # See: https://github.com/jesseduffield/lazygit/blob/master/docs/Config.md
      settings = {
        gui = {
          theme = {
            authorColors = {
              "${config.khanelinix.user.fullName}" = "#c6a0f6";
              "dependabot[bot]" = "#eed49f";
            };
            branchColorPatterns = {
              "^main$" = "#ed8796";
              "^master$" = "#ed8796";
              "^dev" = "#8bd5ca";
            };
          };
          nerdFontsVersion = "3";
          # Hide X of N on lists
          showListFooter = false;
          showRandomTip = false;
          # Hide keymap hints
          # showBottomLine = false;
          expandFocusedSidePanel = true;
          shortTimeFormat = "15:04";
        };

        git = {
          overrideGpg = true;
          mainBranches = [
            "main"
            "master"
            "develop"
          ];
        };

        os = {
          editPreset = lib.mkIf config.khanelinix.programs.terminal.editors.neovim.enable "nvim";
        };

        customCommands = import ./custom-commands.nix;
      };
    };
  };
}
