{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.programs.terminal.tools.fzf;
in
{
  options.khanelinix.programs.terminal.tools.fzf = {
    enable = lib.mkEnableOption "fzf";
  };

  config = mkIf cfg.enable {
    programs.fzf =
      lib.khanelinix.shellIntegrations config [
        "bash"
        "fish"
      ]
      // {
        # Fzf documentation
        # See: https://github.com/junegunn/fzf#configuration
        enable = true;

        defaultCommand = "${lib.getExe pkgs.fd} --type=f --hidden --exclude=.git";
        defaultOptions = [
          "--layout=reverse" # Top-first.
          "--exact" # Substring matching by default, `'`-quote for subsequence matching.
          "--bind=alt-a:select-all"
          "--multi"
          "--no-mouse"
          "--info=inline"

          # Style and widget layout
          "--ansi"
          "--with-nth=1.."
          "--pointer=' '"
          "--header-first"
          "--border=rounded"
        ];

        fileWidget = {
          command = config.programs.fzf.defaultCommand;
          options = [
            "--preview='${lib.getExe pkgs.bat} --color=always --paging=never --line-range=:200 -- {}'"
            "--preview-window=hidden"
            "--bind=alt-p:toggle-preview"
          ];
        };

        historyWidget.command = mkIf config.programs.atuin.enable "";

        # Zsh loads fzf before fzf-tab so the latter keeps Tab.
        enableZshIntegration = false;

        tmux = {
          enableShellIntegration = true;
        };
      };
  };
}
