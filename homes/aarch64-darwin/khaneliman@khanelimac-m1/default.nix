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

  home.stateVersion = "26.05";
}
