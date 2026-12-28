{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.khanelinix) enabled;
in
{
  imports = [
    inputs.jovian.nixosModules.default
    ./disks.nix
    ./hardware.nix
    ./network.nix
    # ./specializations.nix
  ];

  hardware.amdgpu.overdrive.enable = true;

  # The Deck sits on Wi-Fi with no cable; power save yields 45 ms to 1.2 s
  # LAN latency and dropped mDNS responses, which breaks remote deploys.
  networking.networkmanager.wifi.powersave = false;

  # On resume irqbalance tries to move the kernel-managed NVMe queues.
  systemd.services.irqbalance.serviceConfig.ExecStart = [
    ""
    "${lib.getExe config.services.irqbalance.package} --journal --banmod=nvme"
  ];

  boot = {
    kernelParams = [
      "amdgpu.sg_display=0"
      "amdgpu.dcdebugmask=0x10"
      # A wedged Navi 10 spent four days in SDMA ring-reset loops that never
      # cleared. Let the driver escalate to a full GPU reset instead.
      "amdgpu.gpu_recovery=1"
    ];

    # Linux 7.5 enables fence interrupts before KFD starts. Otherwise this
    # Navi 10 waits twice for SDMA0's 500 ms fallback timer on every boot.
    kernelPatches =
      lib.optional (lib.versions.majorMinor config.boot.kernelPackages.kernel.version == "7.4")
        {
          name = "amdgpu-fence-interrupts-before-kfd";
          patch = pkgs.fetchpatch2 {
            url = "https://github.com/torvalds/linux/commit/5b63c87c384a7ef821d975fa37e57ec77e0e27de.patch";
            hash = "sha256-YI5mxhmQdHsyV8DeIY1tjwQRoujZiZH+4ieeSRevWWE=";
          };
        };

    # amdgpu loads in the initrd, before the root firmware path exists.
    initrd.extraFirmwarePaths = [ "edid/XL2420G.bin" ];
  };

  # The XL2420G's G-SYNC module rejects amdgpu's EDID read on DisplayPort
  # (drm/amd#927), leaving one 640x480 mode. Load the EDID from firmware.
  # `e` forces DP-3 on: amdgpu otherwise probes DDC first and never reaches
  # the override. DP-3 then reports connected even with nothing attached.
  hardware.display = {
    edid.linuxhw.XL2420G = [
      "XL2420G"
      "2E7C0DC569A3"
    ];
    outputs.DP-3 = {
      edid = "XL2420G.bin";
      # Match Gamescope so the console handoff doesn't retrain the link
      # between the EDID's preferred 60 Hz and 144 Hz.
      mode = "1920x1080@144e";
    };
  };

  users = {
    manageLingering = true;
    users.${config.khanelinix.user.name}.linger = true;
  };

  khanelinix = {
    nix = enabled;

    archetypes = {
      gaming = enabled;
      personal = enabled;
    };

    environments = {
      home-network = enabled;
    };

    hardware = {
      audio = {
        enable = true;
      };

      bluetooth = enabled;
      cpu.amd = enabled;
      gpu.amd = enabled;
      opengl = enabled;
      rgb.openrgb.enable = true;

      storage = {
        enable = true;
        ssdEnable = true;
      };

      tpm = enabled;
    };

    programs = {
      graphical = {
        desktop-environment = {
          plasma = {
            enable = true;
          };
        };
      };
    };

    services = {
      avahi = enabled;
      geoclue = enabled;
      ollama.enable = false;
      ollama-ui.enable = false;
      power = enabled;
      printing = enabled;

      openssh = {
        enable = true;
      };
    };

    security = {
      keyring = enabled;
      sudo-rs = enabled;
      # sops = {
      #   enable = true;
      #   sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
      #   defaultSopsFile = lib.getFile "secrets/bruddynix/default.yaml";
      # };
    };

    # System half of the home's agent tooling: managed Codex requirements,
    # T3 Code policy, and memory/OOM protection.
    suites.development = {
      enable = true;
      aiEnable = true;
    };

    system = {
      boot = {
        enable = true;
        # TODO: configure
        # secureBoot = true;
        plymouth = true;
        silentBoot = true;
      };

      fonts = enabled;
      locale = enabled;
      networking = {
        enable = true;
        # Steam Deck UI first-time setup requires NetworkManager
        manager = "networkmanager";
      };
      time = enabled;
    };

    theme = {
      # gtk = enabled;
      # qt = enabled;
      catppuccin = enabled;
      stylix = enabled;
    };

    user.name = "bruddy";
  };

  # Home Manager installs the same style without changing the package closure.
  stylix.targets.gtksourceview.enable = false;

  services = {
    flatpak.update = {
      onActivation = true;
      auto = {
        enable = true;
        onCalendar = "*-*-* 06:00:00";
      };
    };
  };

  environment.variables =
    lib.mkIf config.khanelinix.programs.graphical.desktop-environment.gnome.enable
      {
        # Fix black bars in gnome
        GSK_RENDERER = "ngl";
        # Fix mouse pointer in gnome
        NO_POINTER_VIEWPORT = "1";
      };

  jovian = {
    steam = {
      enable = true;
      autoStart = true;
      user = "bruddy";
      desktopSession = "plasma";
    };
    # This is a desktop with a discrete Navi 10, not a Deck APU. SteamOS's
    # amdgpu cmdline, sysctls, earlyoom, and automount tuning target the
    # handheld and conflicted with the host's own dcdebugmask.
    steamos.useSteamOSConfig = false;
  };

  # drkonqi cannot reach a display inside the gamescope session, so every
  # coredump spawns a crashing drkonqi that itself dumps core: 20k loops per
  # boot and a journal too noisy to diagnose anything.
  systemd.services."drkonqi-coredump-processor@".wantedBy = lib.mkForce [ ];

  nix.settings = {
    cores = 8;
    max-jobs = 8;
  };

  system.stateVersion = "26.05";
}
