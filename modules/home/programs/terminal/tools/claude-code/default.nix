{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    ;

  cfg = config.khanelinix.programs.terminal.tools.claude-code;
  mcpModuleEnabled = config.khanelinix.programs.terminal.tools.mcp.enable or false;
  # enableMcpIntegration ships every shared server in Home Manager's generated
  # plugin and disables entries only through `disabledMcpjsonServers`, which
  # Claude Code does not apply to plugin servers, so disabled servers still
  # start and list their tools. Pass only enabled servers instead.
  isMcpServerEnabled = server: lib.hm.mcp.resolveEnabled server != false;
  enabledMcpServers = lib.mapAttrs (
    name: server:
    lib.hm.mcp.transformMcpServer {
      inherit server;
      exclude = [ "enabled" ];
      extraTransforms = [ (lib.hm.mcp.wrapEnvFilesCommand { inherit pkgs name; }) ];
    }
  ) (lib.filterAttrs (_: isMcpServerEnabled) config.programs.mcp.servers);
  aiTools = import (lib.getFile "modules/common/ai-tools") {
    inherit lib pkgs;
    gatewayAvailable = config.khanelinix.services.cliproxyapi.enable or false;
    pluginSource = inputs.claude-plugins-official;
  };
  hooks = lib.zipAttrsWith (_: values: lib.concatLists values) (
    lib.importFiles ./hooks {
      inherit
        aiTools
        claudeNotify
        config
        lib
        pkgs
        ;
    }
  );

  claudeIcon = ./assets/claude.ico;
  claudeNotify = import ./notify.nix { inherit config lib pkgs; };
  quotaWarmup = import ./quota-warmup.nix { inherit pkgs; };

  # Codex-style status line: model+reasoning, session/worktree, context, speed,
  # limits.
  # Rate-limit fields only appear for Claude.ai subscribers, so guard for null.
  statusLineScript = pkgs.writeShellApplication {
    name = "claude-statusline";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      input=$(cat)

      # Output speed: token-weighted over the last 5 responses from the latest
      # model, timed from request send to final block, so it includes time to
      # first token. Transcripts without api-request entries (2.1.261 and
      # older) hide the segment.
      tps=""
      transcript=$(jq -r '.transcript_path // empty' <<<"$input")
      if [[ -r "$transcript" ]]; then
        tps=$(tail -n 400 "$transcript" | jq -nRr '
          def ms: (.[0:19] + "Z" | fromdateiso8601) * 1000 + (.[20:23] | tonumber? // 0);
          [inputs | fromjson?] |
          (map(select(.type == "api-request") | {key: .id, value: (.timestamp | ms)}) | from_entries) as $sent |
          [ map(select(.type == "assistant" and $sent[.requestRef // ""] != null))
            | group_by(.requestRef)[]
            | (map(.timestamp | ms) | max) as $end
            | { model: .[0].message.model,
                tokens: (map(.message.usage.output_tokens // 0) | max),
                ms: ($end - $sent[.[0].requestRef]),
                end: $end } ]
          | sort_by(.end) | reverse
          | (.[0].model // null) as $model
          | map(select(.model == $model)) | .[:5]
          | (map(.tokens) | add // 0) as $tokens | (map(.ms) | add // 0) as $ms
          | if $ms > 0 then $tokens * 1000 / $ms | round | tostring else empty end
        ' || true)
      fi

      jq -r --arg tps "$tps" '
        def pc(v): (v // 0) | floor | tostring;
        (.model.display_name // "?") as $name |
        (.session_name // "") as $session |
        (.worktree.branch // .workspace.git_worktree // "") as $branch |
        ( "[" + $name
          + (if ((.model.id // "") | test("\\[1m\\]")) and (($name | ascii_downcase) | test("1m") | not)
             then " ·1M" else "" end)
          + (if (.effort.level // "") != "" then " " + .effort.level else "" end)
          + (if .thinking.enabled == true then " +think" else "" end)
          + "]" )
        + " 📁 " + (((.workspace.current_dir // .cwd // "") | split("/") | last))
        + (if $session != "" then " · " + $session else "" end)
        + (if $branch != "" then " | 🌿 " + $branch else "" end)
        + (if .pr.number != null
           then " | PR#" + (.pr.number | tostring)
             + (if (.pr.review_state // "") != "" then " " + .pr.review_state else "" end)
           else "" end)
        + (if .context_window.used_percentage != null
           then " | ctx " + pc(.context_window.used_percentage) + "%"
           else "" end)
        + (if $tps != "" then " | " + $tps + " tok/s" else "" end)
        + (if .rate_limits.five_hour.used_percentage != null
           then " | 5h " + pc(.rate_limits.five_hour.used_percentage) + "%"
           else "" end)
        + (if .rate_limits.seven_day.used_percentage != null
           then " | 7d " + pc(.rate_limits.seven_day.used_percentage) + "%"
           else "" end)
      ' <<<"$input"
    '';
  };

  subagentStatusLineScript = pkgs.writeShellApplication {
    name = "claude-subagent-statusline";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      jq -cr '
        .tasks[] |
        (.name // .type // "agent") as $name |
        ((.model // "") | sub("^claude-"; "")) as $model |
        (.status // "unknown") as $status |
        (.cwd // "" | split("/") | last) as $dir |
        (.contextWindowSize // 0) as $capacity |
        (.tokenCount // 0) as $tokens |
        {
          id,
          content: (
            $name
            + (if $model != "" then " [" + $model + "]" else "" end)
            + " · " + $status
            + (if $capacity > 0
               then " · ctx " + (($tokens * 100 / $capacity) | floor | tostring) + "%"
               else "" end)
            + (if $dir != "" then " · " + $dir else "" end)
          )
        }
      '
    '';
  };
in
{
  imports = [
    ./lsp.nix
    ./permissions.nix
  ];

  options.khanelinix.programs.terminal.tools.claude-code = {
    enable = mkEnableOption "Claude Code configuration";
    quotaWarmup.enable = mkEnableOption "periodic Claude subscription quota warmup";
  };

  config = mkIf cfg.enable {
    # Mutable settings retain undeclared hook events, including commands whose
    # store paths can be collected. Own the whole hook map, not other settings.
    home.activation.claudeCodeHooks = mkIf config.programs.claude-code.mutableSettings (
      lib.hm.dag.entryAfter [ "claudeCodeSettings" ] (
        lib.hm.generators.mkImpureConfigMerger {
          inherit pkgs;
          path = "${config.programs.claude-code.configDir}/settings.json";
          staticSettings = (pkgs.formats.json { }).generate "claude-code-hooks.json" {
            inherit (config.programs.claude-code.settings) hooks;
          };
          jqOperation = ''if ($dynamic | type) == "object" then $dynamic + $static else error("expected a JSON object") end'';
          format = "json";
          empty = "{}";
          mode = "600";
        }
      )
    );

    systemd.user = mkIf pkgs.stdenv.hostPlatform.isLinux {
      services.ai-quota-warmup-claude = mkIf cfg.quotaWarmup.enable {
        Unit.Description = "Warm Claude CLI quota window";
        Service = {
          Type = "oneshot";
          CacheDirectory = "claude-quota-warmup";
          ExecStart = lib.escapeShellArgs [
            (lib.getExe quotaWarmup)
            (lib.getExe config.programs.claude-code.package)
            "--settings"
            (builtins.toJSON {
              env = {
                ANTHROPIC_BASE_URL = "https://api.anthropic.com";
                ANTHROPIC_AUTH_TOKEN = "";
                CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY = "0";
              };
            })
            "--model"
            "haiku"
            "--safe-mode"
            "--no-session-persistence"
            "-p"
            "hi"
          ];
          TimeoutStartSec = "2min";
        };
      };
      timers.ai-quota-warmup-claude = mkIf cfg.quotaWarmup.enable {
        Unit.Description = "Warm Claude quota every 5h1m";
        Timer = {
          # Re-arm after every user-manager restart, not a past calendar date.
          OnStartupSec = "2min";
          OnUnitActiveSec = "5h1m";
          AccuracySec = "30s";
          Unit = "ai-quota-warmup-claude.service";
        };
        Install.WantedBy = [ "timers.target" ];
      };
      # PreCompact prunes context-backups during compaction; tmpfiles acts as a
      # backstop during idle periods so old transcripts still expire.
      tmpfiles.rules = [
        "e ${config.xdg.dataHome}/claude-code/context-backups - - - 3d"
      ];
    };

    # Install Claude icon for notifications
    xdg.dataFile."icons/claude.ico".source = claudeIcon;

    home.shellAliases = {
      # bypassPermissions still honors `ask` rules, and permission rules union
      # across settings scopes instead of overriding, so `--settings` cannot
      # clear an ask rule that user settings define. permissions.nix therefore
      # keeps its ask lists limited to rules that tighten a profile's own
      # baseline mode, which is what lets this alias run prompt-free. `deny`
      # merges the same way, so the rm -rf / circuit breaker still applies here.
      "claude-unsafe" = "claude --permission-mode bypassPermissions";
    };

    programs.claude-code = {
      enable = true;
      mutableSettings = true;
      configDir = "${config.xdg.configHome}/claude";

      mcpServers = mkIf mcpModuleEnabled enabledMcpServers;

      settings = {
        inherit hooks;

        model = "claude-opus-5-6";
        skillListingBudgetFraction = 0.02;
        # This overlay requires a named request, so keep its name but not its description.
        skillOverrides.show-me-your-work = "name-only";
        autoMemoryEnabled = !aiTools.claudeCode.okfMemoryEnabled;
        outputStyle = "concise";
        theme = "dark";
        # Usage credits
        # fastMode = true;
        cleanupPeriodDays = 90;
        verbose = true;
        worktree.baseRef = "head";
        attribution = {
          commit = "";
          pr = "";
          sessionUrl = false;
        };

        statusLine = {
          type = "command";
          command = lib.getExe statusLineScript;
          padding = 0;
          refreshInterval = 5;
        };

        subagentStatusLine = {
          type = "command";
          command = lib.getExe subagentStatusLineScript;
        };

        env = {
          # Explicit values also clear gateway settings retained by the mutable merge.
          ANTHROPIC_BASE_URL = "https://api.anthropic.com";
          ANTHROPIC_AUTH_TOKEN = "";
          CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY = "0";
          CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS = toString aiTools.workerConcurrencyLimit;
          # Custom Anthropic endpoints disable deferred MCP tool loading unless
          # explicitly enabled.
          ENABLE_TOOL_SEARCH = "true";
          USE_BUILTIN_RIPGREP = "0";
        };
      };

      inherit (aiTools.claudeCode) agents commands plugins;
      inherit (aiTools.claudeCode) skills;
      context = aiTools.claudeCode.contextOverride;
    };
  };
}
