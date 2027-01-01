{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    ;

  cfg = config.khanelinix.programs.terminal.tools.antigravity-cli;
  mcpModuleEnabled = config.khanelinix.programs.terminal.tools.mcp.enable or false;
  aiTools = import (lib.getFile "modules/common/ai-tools") { inherit lib pkgs; };
in
{
  imports = [
    ./permissions.nix
  ];

  options.khanelinix.programs.terminal.tools.antigravity-cli = {
    enable = mkEnableOption "Antigravity CLI configuration";
    trustedPaths = lib.khanelinix.mkOpt (lib.types.listOf lib.types.str) [ ] ''
      Additional absolute directory paths marked as trusted workspaces.
    '';
    trustedProjects = lib.khanelinix.mkOpt (lib.types.listOf lib.types.str) [ ] ''
      Project directory names under khanelinix.user.workspaceDirectory marked as trusted workspaces.
    '';
  };

  config = mkIf cfg.enable {
    home = {
      # TODO: Upstream to home manager?
      file = {
        ".gemini/config/plugins/okf-memory".source = lib.mkDefault aiTools.antigravityCli.okfMemoryPlugin;
        ".gemini/config/plugins/technical-writing".source =
          lib.mkDefault aiTools.antigravityCli.technicalWritingPlugin;
        ".gemini/config/plugins/worker-lanes".source =
          lib.mkDefault aiTools.antigravityCli.workerLanesPlugin;
      };
      shellAliases = {
        # Control overrides
        "agy-continue" = "agy --continue";
        "agy-sandbox" = "agy --sandbox";
        "agy-safe" = "agy --sandbox";
        "agy-unsafe" = "agy --dangerously-skip-permissions";

        # Task shortcuts
        "agy-deep" = "agy --model \"gemini-4-neon-xhigh\"";
        "agy-quick" = "agy --model \"gemini-helium-high\"";
        "agy-nano" = "agy --model \"gemini-helium-low\"";
      };
    };

    programs.antigravity-cli = {
      enable = true;
      # agy saves through the symlink, so a store link fails every save,
      # first-run setup included.
      mutableSettings = true;
      enableMcpIntegration = mkIf mcpModuleEnabled true;
      mcpServers.bevy-brp.disabled = true;

      settings =
        let
          statusLineScript = pkgs.writeShellApplication {
            name = "agy-statusline";
            runtimeInputs = [ pkgs.jq ];
            text = ''
              input=$(cat)
              jq -r '
                def pc(v): (v // 0) | floor | tostring;
                (.model.display_name // .model // "?") as $name |
                ( "[" + $name
                  + (if (.effort.level // "") != "" then " " + .effort.level else "" end)
                  + (if .thinking.enabled == true then " +think" else "" end)
                  + "]" )
                + " 📁 " + (((.workspace.current_dir // .cwd // "") | split("/") | last))
                + (if .context_window.used_percentage != null
                   then " | ctx " + pc(.context_window.used_percentage) + "%"
                   else "" end)
              ' <<<"$input"
            '';
          };

          titleScript = pkgs.writeShellApplication {
            name = "agy-title";
            runtimeInputs = [ pkgs.jq ];
            text = ''
              input=$(cat)
              jq -r '
                (.model.display_name // .model // "?") as $name |
                "agy | " + $name + " | 📁 " + (((.workspace.current_dir // .cwd // "") | split("/") | last))
              ' <<<"$input"
            '';
          };

        in
        {
          # The CLI drops artifactReviewPolicy, enableTerminalSandbox,
          # runningLightSpeed, toolPermission, and verbosity on every save, so
          # declaring them here only holds until the first write. The sandbox
          # flag already lives in the editor's config.json.
          model = "Orchestrator (Neon)";
          historySize = 5000;
          allowNonWorkspaceAccess = true;
          altScreenMode = "always";
          colorScheme = "tokyo night";
          notifications = true;
          showTips = false;
          showFeedbackSurvey = false;

          statusLine = {
            type = "command";
            command = lib.getExe statusLineScript;
            enabled = true;
          };

          title = {
            type = "command";
            command = lib.getExe titleScript;
            enabled = true;
          };

          trustedWorkspaces =
            let
              githubRoot = config.khanelinix.user.workspaceDirectory;
            in
            cfg.trustedPaths ++ map (project: "${githubRoot}/${project}") cfg.trustedProjects;
        };

      skills = aiTools.antigravityCli.projectedSkills;
      context = {
        AGENTS = aiTools.base;
      };
    };

    # agy writes one log file per process and never deletes old ones. The
    # CodexBar usage poller alone adds thousands a day.
    systemd.user.tmpfiles.rules = mkIf pkgs.stdenv.hostPlatform.isLinux [
      "e %h/.gemini/antigravity-cli/log - - - 3d"
    ];
  };
}
