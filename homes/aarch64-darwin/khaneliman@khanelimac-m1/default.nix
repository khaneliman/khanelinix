{
  config,
  lib,

  ...
}:
let
  inherit (lib.khanelinix) enabled;
in
{
  imports = [
    ../../user-identity.nix
    ../../personal-preferences.nix
    ../../credentials.nix
    ../../fleet-ssh.nix
  ];
  khanelinix = {
    user = {
      enable = true;
      name = "khaneliman";
    };

    environments = {
      home-network = enabled;
    };

    suites = {
      common = enabled;
      # Runs T3 Code agent threads for the other hosts. It carries the agent
      # CLIs and their tools, not a workstation's desktop apps, editor, local
      # models, or the gateway and the harnesses that need it.
      development = {
        enable = true;
        aiEnable = true;
        nixEnable = true;
        packageProfile = "core";
      };
    };

    programs = {
      graphical = {
        apps = {
          claude-desktop.enable = false;
          codex-desktop.enable = false;
        };
        editors.antigravity.enable = false;
      };

      terminal = {
        editors.neovim.enable = false;

        tools = {
          codexbar.enable = false;
          github-copilot-cli.enable = false;
          lazygit = enabled;
          opencode.enable = false;
          pi-coding-agent.enable = false;
          ssh = enabled;
        };
      };
    };

    services = {
      cliproxyapi.enable = false;
      ollama.enable = false;
      sops = {
        enable = false;
        defaultSopsFile = lib.getFile "secrets/khanelimac/khaneliman/default.yaml";
        sshKeyPaths = [ "${config.home.homeDirectory}/.ssh/id_ed25519" ];
      };
    };

    theme.catppuccin = enabled;
  };

  home.shellAliases = {
    lg = "lazygit";
  };

  services.exo.enable = false;

  programs.t3code.clientSettings = lib.mkIf config.programs.t3code.enable {
    loadBalancingWeights = {
      # khanelinix: prefer.
      "9543d727-e5f3-416d-8b29-7b09efc9d529" = 100;
      # khanelimac: less often.
      "e1219191-0509-4bd7-8b5f-9df9f99709bd" = 25;
      # khanelimac-m1: normal.
      "afae7440-1876-4f0e-991a-d2161bcc53d3" = 50;
    };
  };

  home.stateVersion = "26.05";
}
