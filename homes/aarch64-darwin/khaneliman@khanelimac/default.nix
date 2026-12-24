{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib.khanelinix) decode enabled;
  work = decode "YXVzdGluLmhvcnN0bWFuQG5yaS1uYS5jb20=";
  workGitIdentity = pkgs.writeText "git-work-identity" ''
    [user]
      email = ${work}
  '';
in
{
  imports = [
    ../../identity.nix
    ../../unifi.nix
    ./raycast.nix
  ];
  khanelinix = {
    user = {
      enable = true;
      name = "khaneliman";
    };

    environments = {
      home-network = enabled;
    };

    programs = {
      graphical = {
        apps = {
          thunderbird =
            let
              # Not super secret, just doesn't need to be scraped so easily.
              outlook = lib.khanelinix.decode "a2hhbmVsaW1hbjEyQG91dGxvb2suY29t";
              personal = lib.khanelinix.decode "YXVzdGluLm0uaG9yc3RtYW5AZ21haWwuY29t";
            in
            {
              accountsOrder = [
                "khaneliman12@gmail.com"
                personal
                outlook
              ];
              extraEmailAccounts = {
                ${outlook} = {
                  address = outlook;
                  flavor = "outlook.office365.com";
                };
                ${personal} = {
                  address = personal;
                  flavor = "gmail.com";
                };
              };
            };
        };

        browsers = {
          firefox = {
            extensions.installMethod = "policy";
            hardwareDecoding = true;
            settings = {
              "dom.ipc.processCount.webIsolated" = 9;
              "dom.maxHardwareConcurrency" = 16;
              "media.av1.enabled" = false;
              "media.ffvpx.enabled" = false;
              "media.hardware-video-decoding.force-enabled" = true;
              "media.hardwaremediakeys.enabled" = true;
              "media.navigator.mediadatadecoder_vpx_enabled" = true;
              "media.rdd-vpx.enabled" = false;
            };
          };
        };
      };

      terminal = {
        emulators.cmux = enabled;

        tools = {
          git = {
            enable = true;
            includes = [
              {
                # NOTE: include is inert until work repos live in ~/work.
                condition = "gitdir:~/work/";
                path = workGitIdentity;
              }
            ];
          };
          herdr = enabled;
          mcp.firefox = enabled;
          mcp.freecad = enabled;
          sesh = enabled;
          ssh = enabled;
          tmux = enabled;
        };
      };
    };

    services = {
      cargo-sweep = {
        enable = true;
        buildDir = "/Volumes/BuildScratch/cargo";
      };
      sops = {
        enable = true;
        defaultSopsFile = lib.getFile "secrets/khanelimac/khaneliman/default.yaml";
        sshKeyPaths = [ "${config.home.homeDirectory}/.ssh/id_ed25519" ];
      };
    };

    roles = {
      desktop = enabled;
      developer = enabled;
      creator = enabled;
    };

    suites.development = {
      azureEnable = true;
      dotnetEnable = true;
      gameEnable = true;
    };

    theme.tokyonight = enabled;
  };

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

  programs.mcp.servers.filesystem.args = [
    config.home.homeDirectory
    "${config.home.homeDirectory}/Documents"
    "${config.home.homeDirectory}/khanelinix"
    "${config.home.homeDirectory}/github"
    "/nix/store"
  ];

  sops.secrets = lib.mkIf config.khanelinix.services.sops.enable {
    nix = {
      sopsFile = lib.getFile "secrets/khaneliman/default.yaml";
      path = "${config.home.homeDirectory}/.config/nix/nix.conf";
    };
  };

  home.stateVersion = "26.05";
}
