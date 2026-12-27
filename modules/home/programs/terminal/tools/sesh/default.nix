{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf types;
  inherit (lib.khanelinix) mkOpt;

  cfg = config.khanelinix.programs.terminal.tools.sesh;

  githubRoot = config.khanelinix.user.workspaceDirectory;
  previewCommand = "eza --all --git --icons --color=always {}";
  seshWindowNames = [
    "git"
    "files"
    "shell"
  ];
  editorSession = name: path: {
    inherit name path;
    startup_command = "tmux rename-window editor && exec nvim";
    windows = seshWindowNames;
  };
in
{
  options.khanelinix.programs.terminal.tools.sesh = {
    enable = mkEnableOption "sesh";
    pinnedPaths =
      mkOpt (types.attrsOf types.str) { }
        "Named absolute directory paths to preconfigure as sesh sessions.";
    pinnedProjects =
      mkOpt (types.listOf types.str) [ ]
        "Project directory names under khanelinix.user.workspaceDirectory to preconfigure as sesh sessions.";
  };

  config = mkIf cfg.enable {
    home.packages = [
      (pkgs.writeShellApplication {
        name = "sesh-pick";
        runtimeInputs = [
          pkgs.git
          pkgs.fzf
          pkgs.python3
        ];
        text = ''
          exec python3 ${./picker.py} ${lib.escapeShellArg githubRoot} ${lib.optionalString config.programs.zellij.enable "--zellij"} "$@"
        '';
      })
    ];

    home.shellAliases = {
      sl = "sesh list";
      tl = "sesh last";
      troot = ''sesh connect --root "$(pwd)"'';
      ts = "sesh-pick";
    };

    programs.sesh = {
      enable = true;
      # The tmux module owns the sesh key bindings alongside its other binds.
      enableTmuxIntegration = false;

      settings = {
        blacklist = [ "scratch" ];
        dir_length = 2;
        sort_order = [
          "config"
          "tmux"
          "zoxide"
        ];
        default_session.preview_command = previewCommand;
        session =
          lib.mapAttrsToList editorSession cfg.pinnedPaths
          ++ map (name: editorSession name "${githubRoot}/${name}") cfg.pinnedProjects;
        wildcard =
          map
            (pattern: {
              inherit pattern;
              preview_command = previewCommand;
            })
            [
              "${githubRoot}/*"
              "~/.local/share/worktrees/*"
              "~/.local/share/worktrees/*/*"
            ];
        window = [
          {
            name = "git";
            startup_script = "lazygit";
          }
          {
            name = "files";
            startup_script = "yazi";
          }
          {
            name = "shell";
          }
        ];
      };
    };
  };
}
