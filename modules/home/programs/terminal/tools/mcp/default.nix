{
  config,
  lib,
  pkgs,
  inputs,
  system,
  ...
}:
let
  inherit (lib)
    getExe
    hasAttrByPath
    mkIf
    ;
  inherit (lib.khanelinix) mkBoolOpt mkOpt;

  cfg = config.khanelinix.programs.terminal.tools.mcp;
  mcpPkgs = inputs.mcp-servers-nix.packages.${system};
  hasTavilyApiKey = hasAttrByPath [ "sops" "secrets" "TAVILY_API_KEY" ] config;
  blenderMcpPackage = pkgs.khanelinix.blender-mcp;
in
{
  imports = [ ./freecad.nix ];

  options.khanelinix.programs.terminal.tools.mcp = {
    enable = lib.mkEnableOption "MCP (Model Context Protocol) servers";

    bevy.enable = mkBoolOpt config.khanelinix.suites.development.gameEnable "Whether to enable the Bevy BRP MCP server.";
    codeReviewGraph.enable = mkBoolOpt true "Whether to register the code-review-graph MCP server.";
    fetch.enable = mkBoolOpt true "Whether to register the fetch MCP server.";
    filesystem = {
      enable = mkBoolOpt true "Whether to register the filesystem MCP server.";
      args = mkOpt (lib.types.listOf lib.types.str) [
        config.home.homeDirectory
        "${config.home.homeDirectory}/Documents"
        "${config.home.homeDirectory}/khanelinix"
        config.khanelinix.user.workspaceDirectory
        "/nix/store"
      ] "Allowed directories for the filesystem MCP server.";
    };
    firefox.enable = lib.mkEnableOption "Mozilla MCP access to an existing Firefox session";
    git.enable = mkBoolOpt true "Whether to register the git MCP server.";
    nixos.enable = mkBoolOpt true "Whether to register the mcp-nixos server.";
    semble.enable = mkBoolOpt true "Whether to register the Semble MCP server.";
    sequentialThinking.enable = mkBoolOpt true "Whether to register the sequential-thinking MCP server.";
    tavily.enable = mkBoolOpt true "Whether to register the Tavily MCP server.";

    unifi = {
      enable = lib.mkEnableOption "read-only UniFi Network tools with a SOPS-managed API key";
      host = lib.mkOption {
        type = lib.types.nonEmptyStr;
        description = "Local UniFi Network console address without scheme or port.";
      };
      certificateFingerprint = lib.mkOption {
        type = lib.types.strMatching "[0-9a-fA-F]{64}";
        description = "SHA-256 fingerprint of the console's HTTPS certificate, as 64 hex digits.";
      };
    };

    blender = {
      enable = lib.mkEnableOption "Blender MCP server and add-on";
      host = lib.mkOption {
        type = lib.types.str;
        default = "localhost";
        description = "Host where the Blender MCP add-on listens.";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 9876;
        description = "Port where the Blender MCP add-on listens.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = lib.optionals cfg.blender.enable [ pkgs.blender ];

    home.activation.blenderMcpExtension = lib.mkIf cfg.blender.enable (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${getExe pkgs.blender} \
          --online-mode \
          --background \
          --command extension install-file \
          "${blenderMcpPackage}/share/blender-mcp/addon/blender_mcp_addon-${blenderMcpPackage.version}.zip" \
          --repo user_default \
          --enable
      ''
    );

    programs.mcp = {
      # MCP documentation
      # See: https://modelcontextprotocol.io/
      enable = true;
      servers = {
        fetch = mkIf cfg.fetch.enable {
          # Native browser and web tools cover routine retrieval.
          enabled = false;
          command = getExe mcpPkgs.mcp-server-fetch;
        };

        filesystem = mkIf cfg.filesystem.enable {
          # Native file and shell tools cover repository-local reads.
          enabled = false;
          command = getExe pkgs.mcp-server-filesystem;
          inherit (cfg.filesystem) args;
        };

        sequential-thinking = mkIf cfg.sequentialThinking.enable {
          enabled = false;
          command = getExe pkgs.mcp-server-sequential-thinking;
        };

        git = mkIf cfg.git.enable {
          # Native shell tools cover Git inspection and mutation.
          enabled = false;
          command = getExe mcpPkgs.mcp-server-git;
        };

        bevy-brp = mkIf cfg.bevy.enable {
          command = getExe pkgs.khanelinix.bevy-brp-mcp;
        };

        blender = mkIf cfg.blender.enable {
          command = getExe blenderMcpPackage;
          env = {
            BLENDER_MCP_HOST = cfg.blender.host;
            BLENDER_MCP_PORT = toString cfg.blender.port;
          };
        };

        firefox-devtools = mkIf cfg.firefox.enable {
          command = getExe pkgs.firefox-devtools-mcp;
          # Attach only when Firefox was explicitly started with --marionette.
          args = [ "--connect-existing" ];
        };

        unifi-network = mkIf (cfg.unifi.enable && config.sops.secrets ? UNIFI_NETWORK_API_KEY) {
          command = getExe pkgs.khanelinix.unifi-network-mcp;
          args = [
            cfg.unifi.host
            cfg.unifi.certificateFingerprint
            config.sops.secrets.UNIFI_NETWORK_API_KEY.path
          ];
        };

        code-review-graph = mkIf cfg.codeReviewGraph.enable {
          enabled = false;
          command = getExe pkgs.code-review-graph;
          args = [ "mcp" ];
        };

        semble = mkIf cfg.semble.enable {
          enabled = false;
          command = lib.getExe' pkgs.semble "semble-mcp";
        };

        tavily = mkIf cfg.tavily.enable (
          {
            enabled = false;
            command = getExe mcpPkgs.tavily-mcp;
          }
          // lib.optionalAttrs hasTavilyApiKey {
            env = {
              TAVILY_API_KEY.file = config.sops.secrets.TAVILY_API_KEY.path;
            };
          }
        );

        # BLOCKED: no packaged Azure DevOps MCP server. Neither
        # mcp-servers-nix nor the pinned nixpkgs ships @azure-devops/mcp, and
        # every server here runs a store path instead of a fetched command.
        # Add the entry once the server is packaged, and read the PAT from
        # sops the same way tavily reads TAVILY_API_KEY.

        nixos = mkIf cfg.nixos.enable {
          # Native nix eval and the pinned source trees cover routine lookups.
          enabled = false;
          command = getExe pkgs.mcp-nixos;
        };
      };
    };
  };
}
