{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.programs.terminal.tools.lazygit;
  difftastic = display: {
    name = "Difftastic (${display})";
    type = "extDiff";
    command = "difft --color=always --background={{colorScheme}} --context={{diffContext}} --width={{width}} --display=${display}";
  };
  batTheme = config.programs.bat.config.theme or null;
  active =
    config.khanelinix.theme.active or {
      danger = "#f7768e";
      secondary = "#7dcfff";
      tertiary = "#bb9af7";
      warning = "#e0af68";
    };
in
{
  options.khanelinix.programs.terminal.tools.lazygit = {
    enable = lib.mkEnableOption "lazygit";
  };

  config = mkIf cfg.enable {
    home.packages = [ pkgs.difftastic ];

    programs.lazygit = {
      enable = true;

      # Lazygit configuration
      # See: https://github.com/jesseduffield/lazygit/blob/master/docs/Config.md
      settings = {
        gui = {
          theme = {
            authorColors = {
              "${config.khanelinix.user.fullName}" = active.tertiary;
              "dependabot[bot]" = active.warning;
            };
            branchColorPatterns = {
              "^main$" = active.danger;
              "^master$" = active.danger;
              "^dev" = active.secondary;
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
          diffRenderers = [
            (difftastic "side-by-side")
            (difftastic "inline")
          ]
          ++ lib.optional config.programs.delta.enable {
            name = "Delta (adaptive)";
            command =
              "delta --{{colorScheme}} --paging=never --side-by-side=hunk,120 --keep-plus-minus-markers --width={{width}}"
              + lib.optionalString (
                config.programs.bat.enable && batTheme != null
              ) " --syntax-theme=${lib.escapeShellArg batTheme}";
          }
          ++ [
            {
              type = "rawGit";
              name = "Git raw";
            }
            { type = "builtin"; }
          ];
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
