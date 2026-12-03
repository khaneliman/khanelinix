# OpenCode formatters configuration module
# Defines code formatters for different programming languages
{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.khanelinix.programs.terminal.tools.opencode.enable {
    programs.opencode.settings.formatter = {
      nixfmt = {
        command = [
          (lib.getExe pkgs.nixfmt)
          "$FILE"
        ];
        extensions = [ ".nix" ];
      };

      csharpier = {
        command = [
          (lib.getExe pkgs.csharpier)
          "$FILE"
        ];
        extensions = [
          ".cs"
        ];
      };

      rustfmt = {
        command = [
          (lib.getExe pkgs.rustfmt)
          "$FILE"
        ];
        extensions = [ ".rs" ];
      };
    };
  };
}
