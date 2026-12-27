{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) types mkEnableOption mkIf;
  inherit (lib.khanelinix) mkOpt;
  inherit (config.khanelinix) user;

  cfg = config.khanelinix.programs.terminal.tools.jujutsu;
in
{
  options.khanelinix.programs.terminal.tools.jujutsu = {
    enable = mkEnableOption "jujutsu";
    signByDefault = mkOpt types.bool true "Whether to sign commits by default.";
    signingKey =
      mkOpt types.str "${config.home.homeDirectory}/.ssh/id_ed25519"
        "The key ID to sign commits with.";
    userName = mkOpt types.str user.fullName "The name to configure jujutsu with.";
    userEmail = mkOpt types.str user.email "The email to configure jujutsu with.";
  };

  config = mkIf cfg.enable {
    home = {
      packages = with pkgs; [
        pkgs.khanelinix.jj-hunk-tool
        lazyjj
      ];

      shellAliases = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        # Work around https://github.com/martinvonz/jj/issues/4508
        jj = "RAYON_NUM_THREADS=4 command jj";
      };
    };

    programs = {
      jujutsu = {
        enable = true;
        package = pkgs.jujutsu;

        # Jujutsu configuration
        # See: https://docs.jj-vcs.dev/latest/config/
        settings = {
          aliases = {
            conflicts = [
              "log"
              "--no-pager"
              "-r"
              "conflicts()"
            ];
            df = [
              "diff"
              "--git"
              "--no-pager"
            ];
            mine = [
              "log"
              "--no-pager"
              "-r"
              "mine_mutable()"
            ];
            ops = [
              "op"
              "log"
              "--no-pager"
              "-n"
              "10"
            ];
            overview = [
              "log"
              "-r"
              "mutable()"
              "-T"
              ''separate(" ", change_id.shortest(8), bookmarks, working_copies, if(conflict, label("conflict", "conflict")), coalesce(description.first_line(), "(undescribed)")) ++ "\n"''
            ];
            recent = [
              "log"
              "--no-pager"
              "-r"
              "ancestors(@, 20)"
            ];
            sd = [
              "show"
              "--git"
              "--no-pager"
            ];
            stack = [
              "log"
              "--no-pager"
              "-r"
              "stack()"
            ];
          };
          user = {
            name = cfg.userName;
            email = cfg.userEmail;
          };
          signing = {
            backend = "ssh";
            # jj defaults to "keep", which only preserves existing signatures.
            behavior = if cfg.signByDefault then "own" else "keep";
            key = cfg.signingKey;
          };
          "revset-aliases" = {
            "closest_bookmark(to)" = "heads(::to & bookmarks())";
            "closest_pushable(to)" =
              ''heads(::to & mutable() & ~description(exact:"") & (~empty() | merges()))'';
            "mine_mutable()" = "mine() & mutable()";
            "stack()" = "trunk()..@";
          };
          ui = {
            default-command = "log";
            diff-editor = [
              "nvim"
              "-c"
              "DiffEditor $left $right $output"
            ];
            diff-instructions = false;
          };
        };
      };
    };
  };
}
