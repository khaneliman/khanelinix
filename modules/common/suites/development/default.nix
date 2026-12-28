{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.suites.development;
  homeCfg = lib.khanelinix.hmUserConfig config;
  t3codeEnabled = homeCfg.khanelinix.programs.terminal.tools.t3code.enable or false;
  aiTools = import (lib.getFile "modules/common/ai-tools") { inherit lib pkgs; };
  tomlFormat = pkgs.formats.toml { };
in
{
  options.khanelinix.suites.development = {
    enable = lib.mkEnableOption "common development configuration";
    aiEnable = lib.mkEnableOption "ai development configuration";
  };

  config = lib.mkIf cfg.enable {
    # nix-direnv pins active devshell profiles directly as GC roots; keeping
    # build-time outputs and derivations of every root retains hundreds of GiB
    # of dead build dependencies across old generations.
    nix.settings = {
      keep-derivations = false;
      keep-outputs = false;
    };

    khanelinix.services.t3code.policy.enable = lib.mkDefault t3codeEnabled;

    environment.etc = lib.mkIf cfg.aiEnable {
      "codex/requirements.toml".source =
        tomlFormat.generate "codex-requirements" aiTools.codex.managedRequirements;
      "codex/hooks".source = aiTools.codex.hooksDir;
    };
  };
}
