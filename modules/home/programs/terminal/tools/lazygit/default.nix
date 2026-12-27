{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.programs.terminal.tools.lazygit;
  branchLog = name: args: {
    inherit name;
    customLogCommand = "git log --color=always ${args} {{branchName}} --";
    wrapLines = false;
  };
  compactGraph = pkgs.writeShellScript "lazygit-compact-graph" ''
    set -o pipefail
    git log --graph --color=always \
      --pretty=format:'%x1e%C(yellow)%h%Creset %C(cyan)%an%Creset  %C(bold)%s%Creset%C(auto)%d%Creset%n%w(72,2,2)%b%w(0,0,0)' \
      "$1" -- |
      ${lib.getExe pkgs.gawk} '
        # Git prefixes even blank body lines with colored graph lanes.
        sub(/\036/, "") { started = skip = 0; print; next }
        {
          line = $0
          gsub(/\033\[[0-9;]*m/, "", line)
          if (line ~ /^[ |\\\/]*$/) {
            if (!skip || line ~ /[\\\/]/) print
            if (started) skip = 1
          } else if (!skip) {
            started = 1
            print
          }
        }
      '
  '';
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
          sidePanelWidth = 0.38;
          expandFocusedSidePanel = true;
          expandedSidePanelWeight = 3;
          shrinkSidePanelsToContent = true;
          showCommandLog = false;
          switchTabsWithPanelJumpKeys = true;
          sidePanels = [
            [ "status" ]
            [
              "files"
              "submodules"
            ]
            [
              "branches"
              "worktrees"
              "remotes"
              "tags"
            ]
            [
              "commits"
              "reflog"
            ]
            [ "stash" ]
          ];
          fileTreeSortOrder = "foldersFirst";
          showRootItemInFileTree = false;
          showNumstatInFilesView = true;
          filterMode = "fuzzy";
          commitHashLength = 5;
          showDivergenceFromBaseBranch = "arrowAndNumber";
          statusPanelView = "allBranchesLog";
          shortTimeFormat = "15:04";
        };

        git = {
          localBranchSortOrder = "recency";
          log.showGraph = "when-maximised";
          allBranchesLogs = [ { name = "All refs"; } ];
          branchLogs = [
            {
              name = "Graph + notes";
              customLogCommand = "${compactGraph} {{branchName}}";
              wrapLines = false;
            }
            (branchLog "Notes" "--pretty=format:'%C(yellow)%h%Creset  %C(cyan)%as%Creset  %C(magenta)%an%Creset  %C(auto)%d%Creset%n%C(bold)%s%Creset%n%w(72,2,2)%b%w(0,0,0)%n'")
            (branchLog "Files" "--stat=72 --no-merges --pretty=format:'%C(yellow)%h%Creset  %s'")
            {
              name = "Mainline";
              firstParent = true;
            }
            (branchLog "Releases" "--first-parent --simplify-by-decoration --decorate=short --pretty=format:'%C(cyan)%as%Creset %C(auto)%d%Creset  %s'")
          ];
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
