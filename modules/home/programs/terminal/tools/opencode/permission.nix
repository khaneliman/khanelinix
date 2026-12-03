{
  config,
  lib,
  ...
}:
let
  cfg = config.khanelinix.programs.terminal.tools.opencode;
  permissions = import (lib.getFile "modules/common/ai-tools/permissions.nix");

  globPermissionAttrs =
    decision: commands:
    builtins.listToAttrs (
      map (command: {
        name = "${command}*";
        value = decision;
      }) commands
    );
in
{
  config = lib.mkIf cfg.enable {
    programs.opencode.settings.permission = {
      # edit covers edit, write, and patch.
      edit = "ask";
      bash =
        globPermissionAttrs "allow" permissions.readOnlyShellCommands
        // globPermissionAttrs "ask" permissions.askShellCommands;
      read = "allow";
      list = "allow";
      glob = "allow";
      grep = "allow";
      webfetch = "ask";
      task = "allow";
      todowrite = "allow";
    };
  };
}
