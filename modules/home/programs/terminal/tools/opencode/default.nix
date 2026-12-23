{
  config,
  lib,
  osConfig ? { },
  pkgs,
  ...
}:
let
  inherit (lib)
    mkDefault
    mkEnableOption
    mkIf
    ;

  cfg = config.khanelinix.programs.terminal.tools.opencode;
  ollamaEnabled =
    (config.services.ollama.enable or false) || (osConfig.services.ollama.enable or false);
  llmCfg = osConfig.khanelinix.services.llm or { };
  swapCfg = llmCfg.llamaSwap or { };
  swapEnabled = (llmCfg.enable or false) && (swapCfg.enable or false);
  localAliases = {
    opencode-local-coder = "qwen3-coder-30b";
    opencode-local-qwen = "qwen3-8-27b";
    opencode-local-streamed = "qwen36-colibri";
  };

  aiTools = import (lib.getFile "modules/common/ai-tools") {
    inherit lib pkgs;
    gatewayAvailable = config.khanelinix.services.cliproxyapi.enable or false;
  };
  deliberateModel = "openai/gpt-6.2-sol";
in
{
  imports = [
    ./formatters.nix
    ./lsp.nix
    ./oh-my-openagent.nix
    ./permission.nix
    ./provider.nix
  ];

  options.khanelinix.programs.terminal.tools.opencode = {
    enable = mkEnableOption "OpenCode configuration";
  };

  config = mkIf cfg.enable {
    xdg.configFile."opencode/cli.json".force = true;

    home.shellAliases = {
      opencode-coding = "opencode --model ${deliberateModel}";
      opencode-deep = "opencode --model openai/gpt-6.3-astra";
      opencode-nano = "opencode --model openai/gpt-6-luna";
      opencode-research = "opencode --agent plan --model ${deliberateModel}";
    }
    // lib.optionalAttrs config.services.exo.enable {
      opencode-exo = ''f(){ model="$1"; shift; opencode --model "exo/$model" "$@"; }; f'';
      opencode-exo-coder = "opencode --model exo/mlx-community/Qwen3-Coder-Next-4bit";
      opencode-exo-gpt-oss = "opencode --model exo/mlx-community/gpt-oss-20b-MXFP4-Q8";
      opencode-exo-qwen = "opencode --model exo/mlx-community/Qwen3.6-35B-A3B-5bit";
    }
    // lib.optionalAttrs ollamaEnabled {
      opencode-ollama = ''f(){ model="$1"; shift; opencode --model "ollama/$model" "$@"; }; f'';
      opencode-ollama-agent = "opencode --model ollama/glm-4.7-flash";
      opencode-ollama-gpt-oss = "opencode --model ollama/gpt-oss:20b";
    }
    // lib.optionalAttrs swapEnabled (
      lib.mapAttrs (_: id: "opencode --model llama-swap/${id}") (
        lib.filterAttrs (_: id: builtins.hasAttr id (swapCfg.clientCatalog or { })) localAliases
      )
    );

    programs.opencode = {
      enable = true;

      enableMcpIntegration =
        let
          mcpModuleEnabled = config.khanelinix.programs.terminal.tools.mcp.enable or false;
        in
        mkIf mcpModuleEnabled true;

      settings = {
        model = deliberateModel;
        share = "manual";
        autoupdate = false;
        small_model = "openai/gpt-6-luna";
        default_agent = "build";
        compaction = {
          auto = true;
          prune = true;
          reserved = 20000;
        };
        command = {
          quick = {
            template = "Make fast, minimal edits and keep responses concise.";
            model = "openai/gpt-6-luna";
            agent = "build";
            subtask = true;
          };
          research = {
            template = "Do deliberate analysis before edits, include caveats and verification steps.";
            model = deliberateModel;
            agent = "build";
          };
          nano = {
            template = "Keep each action minimal and targeted for small-surface modifications.";
            model = "openai/gpt-6-luna";
            agent = "build";
            subtask = true;
          };
        };

        plugin = [
          # Support google account auth
          "opencode-gemini-auth@latest"
          # Support background shell commands
          "opencode-pty@latest"
          # Enhanced agent orchestration and plugin workflow
          "oh-my-openagent@4.19.4"
        ];
      };

      cli = {
        theme.name = mkDefault "opencode";
      };

      agents = aiTools.opencode.renderAgents;
      skills = aiTools.opencode.skillSources;

      context = builtins.readFile aiTools.base;
    };
  };
}
