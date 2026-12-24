{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib.khanelinix) enabled;
in
{
  imports = [
    ./disks.nix
    ./hardware.nix
    ./network.nix
    ./snapper.nix
    ./specializations.nix
  ];

  systemd.services.hyprland-signal-log = {
    description = "Record signals sent to Hyprland in the system journal";
    wantedBy = [ "multi-user.target" ];
    serviceConfig.ExecStart = "${pkgs.bpftrace}/bin/bpftrace -B line ${./hyprland-signals.bt}";
    serviceConfig.Restart = "on-failure";
  };

  users = {
    manageLingering = true;
    users.${config.khanelinix.user.name} = {
      linger = true;
      openssh.authorizedKeys.keys = [
        # `austinserver hermes`
        "no-port-forwarding,no-agent-forwarding,no-X11-forwarding ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG1MjYs1zQ6dxFyNwUTR/1K0QI65nuJ6h1xINWnQEUdy hermes-agent@austinserver"
      ];
    };
  };

  khanelinix = {
    nix = {
      enable = true;
      # useLix = true;
    };

    archetypes = {
      gaming = enabled;
      personal = enabled;
      workstation = enabled;
    };

    environments = {
      home-network = enabled;
    };

    hardware.keyboards.advantage360 = enabled;

    display-managers = {
      gdm.monitors = ./monitors.xml;
      regreet.hyprlandOutput = builtins.readFile ./hyprlandOutput;
    };

    programs.graphical = {
      addons = {
        gamemode.gpuDevice = 1; # AMD GPU is on card1

        noisetorch = {
          enable = false;
          threshold = 95;
          device = "alsa_input.usb-Blue_Microphones_Yeti_Stereo_Microphone_LT_191128065321F39907D0_111000-00.analog-stereo";
          deviceUnit = "sys-devices-pci0000:00-0000:00:01.2-0000:02:00.0-0000:03:08.0-0000:08:00.3-usb3-3\\x2d2-3\\x2d2.1-3\\x2d2.1.4-3\\x2d2.1.4.3-3\\x2d2.1.4.3:1.0-sound-card3-controlC3.device";
        };
      };

      wms = {
        hyprland = {
          enable = true;
          gamemode.vrr.enable = true; # Odyssey G9 (DP-1) supports VRR
        };
        niri = enabled;
        sway = enabled;
      };
    };

    services = {
      avahi = enabled;

      comfyui = {
        enable = true;

        # Keep model weights on nvme0n1p3 instead of bloating /nix/store on /.
        modelsDir = "/var/lib/comfyui-models";
        externalModels = import ./comfyui-models.nix { inherit lib; };

        # A sustained CyberRealistic queue coincided with an AMDGPU context loss.
        # The trigger is unconfirmed; reduce retained RAM and VRAM as conservative
        # containment on the card that also drives the desktop.
        cacheNodeOutputs = false;

        # Increase the prior 2 GiB reserve to give two high-resolution displays
        # more headroom while SDXL, its VAE, and the upscaler exchange residency.
        reserveVramGb = 4;
      };

      swarmui = enabled;

      geoclue = enabled;

      llm = {
        enable = true;

        colibri = {
          # qwen36 is one of the two engines the HIP tier reaches, so this host
          # exercises it.
          hipSupport = true;
        };

        llamaSwap = {
          enable = true;

          # ollama converts some models with its own architecture names, such as
          # gptoss and glm4moelite, which llama.cpp does not recognize. Only
          # tags whose architecture matches upstream belong here, and ollama
          # keeps serving the rest.
          models = {
            "qwen3-8-27b" = {
              tag = "qwen3.8:27b";
              contextSize = 32768;
              # On this 7900 XTX, MTP generated identical code at 36 vs 16 tok/s
              # (Q4_K_M, 32K context, q8_0 KV cache; 2026-09-17 smoke test).
              # Total VRAM was 21.2 GiB, falling to 4.5 GiB after idle unload.
              # Ollama reached 66 tok/s; this route coordinates residency,
              # not backend speed parity. These are not full agent benchmarks.
              extraArgs = [
                "--spec-type"
                "draft-mtp"
              ];
            };

            "qwen3-coder-30b" = {
              tag = "qwen3-coder:30b";
              contextSize = 32768;
              # An editing session sends bursts, so a 300 second hold avoids
              # the 20 second reload of 18 GB between prompts. ollama holds 60
              # seconds instead, because its callers are one-shot.
              ttl = 300;
            };

            # 35B total with 3B active. The int4 container is 23 GB, which
            # exceeds this card, so colibri streams the experts instead.
            "qwen36-colibri" = {
              backend = "colibri";
              modelDir = "/var/lib/llm/colibri/qwen36";
              contextSize = 32768;
              ttl = 300;

              # The tier needs one cache slot per declared expert or it disables
              # itself. A 12 GB budget leaves the compositor room. A 16 GB budget
              # filled the card to 23.9 of 24.0 GiB and the compositor glitched.
              gpu = "0";
              vramBudgetGb = 12;
              cacheSlots = 256;
            };
          };
        };
      };
      power = enabled;
      printing = enabled;

      tailscale = {
        enable = true;
      };

      harmonia = {
        enable = true;
        signKeyPath = config.sops.secrets."harmonia-signing-key".path;
      };

      sunshine = {
        enable = true;
      };

      openssh = {
        enable = true;
      };

      samba = {
        enable = true;
        shares =
          let
            mkShare =
              {
                sharePath,
                comment,
                readOnly ? false,
                ownerOnly ? false,
              }:
              {
                browseable = true;
                inherit comment;
                path = sharePath;
                only-owner-editable = ownerOnly;
                public = true;
                read-only = readOnly;
              };
          in
          {
            public = mkShare {
              comment = "Home Public folder";
              sharePath = "${config.users.users.${config.khanelinix.user.name}.home}/Public/";
            };

            games = mkShare {
              comment = "Games folder";
              sharePath = "/mnt/games/";
              ownerOnly = true;
            };
          };
      };
    };

    security = {
      keyring = enabled;
      sudo-rs = enabled;
      sops = {
        enable = true;
        sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
        defaultSopsFile = lib.getFile "secrets/khanelinix/default.yaml";
      };
    };

    suites.development = {
      enable = true;
      aiEnable = true;
      # FIXME: Re-enable when Podman Desktop's pnpm/Node build no longer makes
      # system rebuilds prohibitively slow.
      # dockerEnable = true;
      sqlEnable = true;
    };

    system = {
      boot = {
        enable = true;
        loader = "limine";
        secureBoot = true;
        plymouth = true;
        silentBoot = true;
        limine.resolution = "3840x2160x32";
      };

      fonts = enabled;
      networking.enable = true;
      time = enabled;
    };

    theme = {
      stylix = {
        enable = true;
        theme = "tokyo-night-dark";
      };
      tokyonight = enabled;
    };
  };

  sops.secrets."khanelinix_khaneliman_ssh_key" = {
    sopsFile = lib.getFile "secrets/khanelinix/khaneliman/default.yaml";
  };

  # One-time key generation:
  #   nix-store --generate-binary-cache-key khanelinix.local-1 secret public
  # Add secret key to secrets/khanelinix/default.yaml:
  #   sops secrets/khanelinix/default.yaml
  # under the key "harmonia-signing-key".
  # Upstream nixpkgs services.harmonia uses DynamicUser = true and User = "harmonia".
  # Systemd LoadCredential reads the key as root before dropping privileges,
  # so no custom sops owner is needed (harmonia is not in /etc/passwd).
  sops.secrets."harmonia-signing-key" = { };

  programs.hyprland.withUWSM = false;

  hardware.amdgpu.overdrive.enable = true;

  # Retain display workarounds while boot and GPU stability remain under investigation.
  boot.kernelParams = [
    "amdgpu.sg_display=0"
    "amdgpu.dcdebugmask=0x10"
    # Trade GPU concurrency for a better chance of keeping Hyprland alive after a queue hang.
    # https://timur.hu/blog/2026/how-does-gpu-recovery-work-on-amd-gpus-on-linux
    "amdgpu.enforce_isolation=1"
  ];

  # Isolation stops ROCm queues whenever graphics work is pending and delays
  # graphics while compute is active. Under a live desktop that starves ComfyUI
  # and stalls rendering, so lift it only while ComfyUI runs.
  systemd.services.comfyui.serviceConfig =
    let
      setIsolation =
        value:
        "+${pkgs.writeShellScript "amdgpu-isolation-${value}" ''
          echo ${value} > /sys/bus/pci/devices/0000:0c:00.0/enforce_isolation
        ''}";
    in
    {
      ExecStartPre = [ (setIsolation "0") ];
      ExecStopPost = [ (setIsolation "1") ];
    };

  services = {
    displayManager.defaultSession = "hyprland";
    irqbalance.enable = false;
    # WS-Discovery already announces the shares. NetBIOS only added a
    # master-browser dispute with the other Samba host, logged every five
    # minutes.
    samba.nmbd.enable = false;
    sysstat = {
      enable = true;
      collect-frequency = "*:0/1";
      collect-args = "-S DISK 1 1";
    };
    sunshine = {
      settings = {
        sunshine_name = "khanelinix";
        capture = "kms";
        encoder = "vaapi";
        adapter_name = "/dev/dri/by-path/pci-0000:0c:00.0-render";
        output_name = 1;
        audio_sink = "alsa_output.pci-0000_0e_00.4.analog-stereo";
        hevc_mode = 3;
        av1_mode = 3;
        global_prep_cmd = builtins.toJSON [
          {
            do = ''if command -v swaymsg >/dev/null 2>&1; then swaymsg "output * dpms on"; fi; if command -v hyprctl >/dev/null 2>&1; then hyprctl dispatch 'hl.dsp.dpms({ action = "on" })'; fi'';
            undo = ''if command -v swaymsg >/dev/null 2>&1; then swaymsg "output * dpms off"; fi; if command -v hyprctl >/dev/null 2>&1; then hyprctl dispatch 'hl.dsp.dpms({ action = "off" })'; fi'';
          }
        ];
      };
    };
  };

  # Dev workstation: include developer/library man pages (man 2/3, devman outputs).
  documentation.dev.enable = true;

  system.stateVersion = "26.05";
}
