{
  lib,
  osConfig ? { },

  ...
}:
let
  inherit (lib.khanelinix) enabled disabled;
in
{
  khanelinix = {
    user = {
      enable = true;
      name = "bruddy";
    };

    environments = {
      home-network = {
        enable = true;
        serverHostname = "austinserver.taild8431e.ts.net";
        serverLocalHostname = "austinserver.local";
      };
    };

    programs = {
      graphical = {
        addons.mangohud.enableSessionWide = false;

        apps = {
          claude-desktop.enable = false;
          codex-desktop.enable = false;
          # 32 GB host and a modpack habit; the 4 GiB default heap stutters on
          # large packs.
          prismlauncher.maxMemoryMiB = 8192;
        };

        editors.antigravity.enable = false;

        browsers = {
          firefox = {
            gpuAcceleration = true;
            hardwareDecoding = true;
            settings = {
              # "dom.ipc.processCount.webIsolated" = 9;
              # "dom.maxHardwareConcurrency" = 16;
              "media.av1.enabled" = false;
              # "media.ffvpx.enabled" = false;
              # "media.hardware-video-decoding.force-enabled" = true;
              "media.hardwaremediakeys.enabled" = true;
            };
          };
        };

        desktop-environment.gnome = {
          # Follow the host's DE selection so this config is inert under plasma
          enable = osConfig.khanelinix.programs.graphical.desktop-environment.gnome.enable or false;
          shell.favorite-apps = [
            "org.gnome.Nautilus.desktop"
            "org.gnome.Console.desktop"
            "firefox-devedition.desktop"
            "steam.desktop"
            "org.prismlauncher.PrismLauncher.desktop"
            "org.vinegarhq.Sober.desktop"
          ];
        };

        desktop-environment.plasma = {
          # Follow the host's DE selection
          enable = osConfig.khanelinix.programs.graphical.desktop-environment.plasma.enable or false;
          panel.launchers = [
            "applications:org.kde.dolphin.desktop"
            "applications:org.kde.konsole.desktop"
            "applications:firefox-devedition.desktop"
            "applications:steam.desktop"
            "applications:org.prismlauncher.PrismLauncher.desktop"
            "applications:org.vinegarhq.Sober.desktop"
          ];
        };
      };

      terminal = {
        # No need for all these on his computer
        emulators = {
          alacritty.enable = false;
          kitty.enable = false;
          wezterm.enable = false;
        };

        media = {
          ncmpcpp = disabled;
        };

        shells.nushell.enable = false;

        tools = {
          # No need for all these on his computer
          carapace.enable = false;
          codexbar.enable = false;
          github-copilot-cli.enable = false;
          jujutsu.enable = false;
          opencode.enable = false;
          pi-coding-agent.enable = false;
          topgrade.enable = false;

          git = {
            enable = true;
          };

          run-as-service = enabled;
          ssh = {
            enable = true;
            authorizedKeys = import ../../../systems/fleet-authorized-keys.nix;
          };
        };
      };
    };

    services = {
      cliproxyapi.enable = false;

      ludusavi = {
        enable = true;
        backupDirectory = "/mnt/austinserver/data/backups/bruddynix";
        networkMount = "/mnt/austinserver/data";
      };
    };

    system = {
      xdg = enabled;
    };

    roles = {
      desktop = enabled;
      gamer = enabled;
    };

    suites = {
      business.enable = false;

      # Runs T3 Code agent threads without desktop AI apps, local models, or
      # gateway harnesses.
      development = {
        enable = true;
        aiEnable = true;
        nixEnable = true;
      };

      networking = enabled;
    };

    theme = {
      catppuccin = enabled;
      stylix = enabled;
    };
  };

  home.stateVersion = "26.05";
}
