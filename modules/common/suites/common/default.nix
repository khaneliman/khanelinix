{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.suites.common;
in
{
  options.khanelinix.suites.common = {
    enable = lib.mkEnableOption "common configuration";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      coreutils
      curl
      fd
      file
      findutils
      killall
      lsof
      pkgs.khanelinix.trace-symlink
      pkgs.khanelinix.trace-which
      pkgs.khanelinix.why-depends
      tldr
      unzip
      wget
    ];

    # The Home Manager zsh module runs compinit itself, after it has extended
    # fpath. A second system-wide run only slows every shell start.
    programs.zsh.enableGlobalCompInit = false;
  };
}
