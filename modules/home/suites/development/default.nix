{
  config,
  lib,
  osConfig ? { },
  pkgs,

  ...
}:
let
  inherit (lib) mkIf mkDefault;
  inherit (lib.khanelinix)
    enabled
    mkPackageProfileOption
    suiteProfileIncludes
    ;

  hasOpenAISecuraKey = lib.hasAttrByPath [ "sops" "secrets" "OPENAI_SECURA_KEY" ] config;
  hasLuarocksApiKey = lib.hasAttrByPath [ "sops" "secrets" "LUAROCKS_API_KEY" ] config;
  hasTavilyApiKey = lib.hasAttrByPath [ "sops" "secrets" "TAVILY_API_KEY" ] config;
  nixBeastConfig = "NIX_CONFIG=$'max-jobs = auto\\ncores = 0'";
  posixTokenExports = lib.optionalString (config.khanelinix.services.sops.enable or false) ''
    if ${lib.boolToString hasOpenAISecuraKey} && [ -f ${
      (config.sops.secrets.OPENAI_SECURA_KEY.path or "/dev/null")
    } ]; then
      OPENAI_KEY="$(cat ${(config.sops.secrets.OPENAI_SECURA_KEY.path or "/dev/null")})"
      export OPENAI_KEY
    fi
    if ${lib.boolToString hasLuarocksApiKey} && [ -f ${
      (config.sops.secrets.LUAROCKS_API_KEY.path or "/dev/null")
    } ]; then
      LUAROCKS_API_KEY="$(cat ${(config.sops.secrets.LUAROCKS_API_KEY.path or "/dev/null")})"
      export LUAROCKS_API_KEY
    fi
    if ${lib.boolToString hasTavilyApiKey} && [ -f ${
      (config.sops.secrets.TAVILY_API_KEY.path or "/dev/null")
    } ]; then
      TAVILY_API_KEY="$(cat ${(config.sops.secrets.TAVILY_API_KEY.path or "/dev/null")})"
      export TAVILY_API_KEY
    fi
  '';
  fishTokenExports = lib.optionalString (config.khanelinix.services.sops.enable or false) /* fish */ ''
    if ${lib.boolToString hasOpenAISecuraKey}; and test -f ${
      (config.sops.secrets.OPENAI_SECURA_KEY.path or "/dev/null")
    }
      set -gx OPENAI_KEY (cat ${(config.sops.secrets.OPENAI_SECURA_KEY.path or "/dev/null")})
    end
    if ${lib.boolToString hasLuarocksApiKey}; and test -f ${
      (config.sops.secrets.LUAROCKS_API_KEY.path or "/dev/null")
    }
      set -gx LUAROCKS_API_KEY (cat ${(config.sops.secrets.LUAROCKS_API_KEY.path or "/dev/null")})
    end
    if ${lib.boolToString hasTavilyApiKey}; and test -f ${
      (config.sops.secrets.TAVILY_API_KEY.path or "/dev/null")
    }
      set -gx TAVILY_API_KEY (cat ${(config.sops.secrets.TAVILY_API_KEY.path or "/dev/null")})
    end
  '';

  cfg = config.khanelinix.suites.development;
  includes = suiteProfileIncludes config cfg;
  exoLibp2pPort = 52416;
  exoLogDir = "${config.home.homeDirectory}/Library/Logs/exo";
  hostName = osConfig.networking.hostName or "";
  containerBackend = osConfig.khanelinix.suites.development.containerBackend or "none";
  colimaEnabled = pkgs.stdenv.hostPlatform.isDarwin && containerBackend == "colima";
  exoEnabled = config.services.exo.enable or false;
  ollamaEnabled = config.services.ollama.enable or false;
  # Launch agents that stay loaded but run only when asked. Either upstream key
  # launches the agent at login.
  onDemandAgent = {
    KeepAlive = lib.mkForce false;
    RunAtLoad = lib.mkForce false;
  };
  onDemandAliases = name: agent: {
    "${name}-start" = "launchctl start ${config.launchd.agents.${agent}.config.Label}";
    "${name}-stop" = "launchctl stop ${config.launchd.agents.${agent}.config.Label}";
  };
  # TODO: Re-enable Linux exo workers when upstream supports AMD GPU acceleration.
  exoDisableWorker = pkgs.stdenv.hostPlatform.isLinux;
  isWSL = osConfig.khanelinix.archetypes.wsl.enable or false;
  subscriptions = pkgs.writeShellApplication {
    name = "ai-subscriptions";
    runtimeInputs = lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.libnotify;
    text = ''
      exec ${lib.getExe pkgs.python3} ${lib.getFile "modules/common/ai-tools/skills/multi-provider-sdlc"}/scripts/subscriptions.py "$@"
    '';
  };
  codexHome = config.home.sessionVariables.CODEX_HOME or "${config.home.homeDirectory}/.codex";
  subscriptionServicePackages =
    lib.optional (config.programs.codex.enable or false) config.programs.codex.package
    ++ lib.optional (config.programs.claude-code.enable or false) config.programs.claude-code.package
    ++ lib.optional (config.programs.antigravity-cli.enable or false
    ) config.programs.antigravity-cli.package;
  subscriptionServicePath = lib.concatStringsSep ":" (
    lib.optional (subscriptionServicePackages != [ ]) (lib.makeBinPath subscriptionServicePackages)
    ++ [
      "${config.home.profileDirectory}/bin"
      "/run/current-system/sw/bin"
    ]
  );
  # agentsview ignores CODEX_HOME, and its Warp provider fails every sync pass
  # when warp.sqlite lacks `agent_conversations`. Pin both roots so the daemon
  # and MCP server see them, not only interactive shells.
  agentsviewPackage = pkgs.symlinkJoin {
    name = pkgs.agentsview.name;
    paths = [ pkgs.agentsview ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/agentsview" \
        --set-default CODEX_SESSIONS_DIR ${lib.escapeShellArg "${codexHome}/sessions"} \
        --set-default WARP_DIR ${pkgs.emptyDirectory}
    '';
    meta = pkgs.agentsview.meta;
  };
in
{
  options.khanelinix.suites.development = {
    enable = lib.mkEnableOption "common development configuration";
    packageProfile = mkPackageProfileOption "Package profile override for development applications.";
    aiEnable = lib.mkEnableOption "ai development configuration";
    azureEnable = lib.mkEnableOption "azure development configuration";
    dockerEnable = lib.mkEnableOption "docker development configuration";
    dotnetEnable = lib.mkEnableOption "dotnet development configuration";
    gameEnable = lib.mkEnableOption "game development configuration";
    goEnable = lib.mkEnableOption "go development configuration";
    kubernetesEnable = lib.mkEnableOption "kubernetes development configuration";
    nixEnable = lib.mkEnableOption "nix development configuration";
    sqlEnable = lib.mkEnableOption "sql development configuration";
  };

  config = mkIf cfg.enable {
    systemd.user = mkIf (cfg.aiEnable && pkgs.stdenv.hostPlatform.isLinux && !isWSL) {
      services.ai-subscriptions = {
        Unit.Description = "Check native AI subscription catalogs without inference";
        Service = {
          Type = "oneshot";
          ExecStart = "${lib.getExe subscriptions} --notify";
          TimeoutStartSec = 90;
          Environment = [
            "PATH=${subscriptionServicePath}"
          ]
          ++ lib.optional (config.programs.codex.enable or false) "CODEX_HOME=${codexHome}"
          ++ lib.optional (config.programs.claude-code.enable or false
          ) "CLAUDE_CONFIG_DIR=${config.programs.claude-code.configDir}";
        };
      };
      timers.ai-subscriptions = {
        Unit.Description = "Monitor AI subscription changes";
        Timer = {
          OnStartupSec = "10m";
          OnUnitActiveSec = "6h";
          RandomizedDelaySec = "5m";
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
    home = {
      packages =
        with pkgs;
        [
          python3
          nodejs
          # FIXME: broken nixpkgs
          # cutter
          jqp
          onefetch
          tree-sitter
          # NOTE: when web ui needed. not cached upstream though
          # (tree-sitter.override {
          #   webUISupport = true;
          # })
        ]
        ++ lib.optionals (!isWSL && includes "standard") [
          bruno
          postman
        ]
        ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && !isWSL && includes "standard") [
          github-desktop
        ]
        ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && !isWSL && includes "maximal") [
          qtcreator
        ]
        # Darwin runs containers through Colima with docker-client instead.
        ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && cfg.dockerEnable) [
          podman
          podman-tui
        ]
        ++ lib.optional (pkgs.stdenv.hostPlatform.isLinux && cfg.dockerEnable && !isWSL) podman-desktop
        ++ lib.optionals (pkgs.stdenv.hostPlatform.isDarwin && cfg.dockerEnable) [
          docker-client
        ]
        ++ lib.optionals cfg.nixEnable [
          hydra-check
          khanelinix.build-by-path
          khanelinix.vim-plugins-review
          nix-bisect
          nix-diff
          nix-fast-build
          nix-health
          nix-index
          nix-output-monitor
          nix-update
          nixpkgs-hammering
          nixpkgs-lint-community
          nixpkgs-review
          nurl
        ]
        # FIXME: diffoscope times out on Hydra for aarch64-darwin, so it is uncached there.
        # Minimal variant: the full package adds about 9 GiB of rarely needed comparators.
        ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && cfg.nixEnable) [
          diffoscopeMinimal
        ]
        ++ lib.optionals (cfg.gameEnable && includes "standard") (
          [
            godot
          ]
          ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            khanelinix.berrycode
            # NOTE: removed from nixpkgs
            # ue4
            unityhub
          ]
        )
        ++ lib.optionals (cfg.gameEnable && includes "maximal") [
          gdevelop
        ]
        ++ lib.optionals cfg.sqlEnable [
          dbeaver-bin
          # NOTE: 1 GB closure addition
          # mysql-workbench
        ]
        ++ lib.optionals cfg.aiEnable [
          subscriptions
          agentsviewPackage
          ccusage
          ck
          khanelinix.codeburn
          code-review-graph
          hunk
          lmstudio
          rtk
          semble
          sqlite
          toon
          tuicr
          workmux
          zat
        ];

      shellAliases = {
        # Nixpkgs
        lua-update = "nix run nixpkgs#luarocks-packages-updater update";
        lua-update-all = ''f(){ nix run nixpkgs#luarocks-packages-updater -- --github-token="$GITHUB_TOKEN" "$@"; }; f'';
        bbp-beast = "${nixBeastConfig} ${lib.getExe pkgs.khanelinix.build-by-path} --fast .";
        npr-beast = "${nixBeastConfig} nixpkgs-review";
        vra = ''f(){ ${nixBeastConfig} ${lib.getExe pkgs.khanelinix.vim-plugins-review} --systems "aarch64-darwin x86_64-linux aarch64-linux" --num-eval-workers 3 "$@"; }; f'';
        vrap = ''f(){ ${nixBeastConfig} ${lib.getExe pkgs.khanelinix.vim-plugins-review} --systems "aarch64-darwin x86_64-linux aarch64-linux" --num-eval-workers 3 "$@" --post-result; }; f'';
        ncs = ''f(){ nix build "nixpkgs#$1" --no-link && nix path-info --recursive --closure-size --human-readable $(nix-build --no-out-link '<nixpkgs>' -A "$1"); }; f'';
        ncsdc = ''f(){ nix build ".#darwinConfigurations.$1.config.system.build.toplevel" --no-link && nix path-info --recursive --closure-size --human-readable $(nix eval --raw ".#darwinConfigurations.$1.config.system.build.toplevel.outPath"); }; f'';
        ncsnc = ''f(){ nix build ".#nixosConfigurations.$1.config.system.build.toplevel" --no-link && nix path-info --recursive --closure-size --human-readable $(nix eval --raw ".#nixosConfigurations.$1.config.system.build.toplevel.outPath"); }; f'';
        nras = ''nixpkgs-review pr "$1" --systems "aarch64-darwin x86_64-linux aarch64-linux"'';
        nra = ''${nixBeastConfig} nixpkgs-review pr "$1" --systems "aarch64-darwin x86_64-linux aarch64-linux"'';
        nraps = ''nixpkgs-review pr "$1" --systems "aarch64-darwin x86_64-linux aarch64-linux" --post-result --num-eval-workers 3'';
        nrap = ''${nixBeastConfig} nixpkgs-review pr "$1" --systems "aarch64-darwin x86_64-linux aarch64-linux" --post-result --num-eval-workers 3'';
        nrapas = ''nixpkgs-review pr "$1" --systems "aarch64-darwin x86_64-linux aarch64-linux" --post-result --num-eval-workers 3 --approve-pr'';
        nrapa = ''${nixBeastConfig} nixpkgs-review pr "$1" --systems "aarch64-darwin x86_64-linux aarch64-linux" --post-result --num-eval-workers 3 --approve-pr'';
        nrds = ''nixpkgs-review pr "$1" --systems "aarch64-darwin"'';
        nrd = ''${nixBeastConfig} nixpkgs-review pr "$1" --systems "aarch64-darwin"'';
        nrdps = ''nixpkgs-review pr "$1" --systems "aarch64-darwin" --post-result'';
        nrdp = ''${nixBeastConfig} nixpkgs-review pr "$1" --systems "aarch64-darwin" --post-result'';
        nrhs = "nixpkgs-review rev HEAD";
        nrh = "${nixBeastConfig} nixpkgs-review rev HEAD";
        nrls = ''nixpkgs-review pr "$1" --systems "x86_64-linux aarch64-linux" --num-eval-workers 2'';
        nrl = ''${nixBeastConfig} nixpkgs-review pr "$1" --systems "x86_64-linux aarch64-linux" --num-eval-workers 2'';
        nrlps = ''nixpkgs-review pr "$1" --systems "x86_64-linux aarch64-linux" --num-eval-workers 2 --post-result'';
        nrlp = ''${nixBeastConfig} nixpkgs-review pr "$1" --systems "x86_64-linux aarch64-linux" --num-eval-workers 2 --post-result'';
        num = ''nix-shell maintainers/scripts/update.nix --argstr maintainer "$1"'';
        nup = ''nix-update --commit -u "$1"'';
        prefetch-sri = ''nix store prefetch-file "$1"'';
        tree-check = "nix build .#vimPlugins.nvim-treesitter.passthru.tests.check-queries";
        tree-update-all = ''./pkgs/applications/editors/vim/plugins/utils/nvim-treesitter/update.py && git add ./pkgs/applications/editors/vim/plugins/nvim-treesitter/generated.nix && git commit -m "vimPlugins.nvim-treesitter: update grammars"'';
        # NOTE: vim-add 'owner/repo'
        vim-add = "nix run nixpkgs#vimPluginsUpdater add";
        # NOTE: vim-update 'plugin-name'
        vim-update = "nix run nixpkgs#vimPluginsUpdater update";
        vim-update-all = ''f(){ nix run nixpkgs#vimPluginsUpdater -- --github-token="$GITHUB_TOKEN" "$@"; }; f'';
        yazi-update = ''f(){ ./pkgs/by-name/ya/yazi/plugins/update.py --plugin "$1" --commit }; f'';
        yazi-update-all = "./pkgs/by-name/ya/yazi/plugins/update.py --all --commit";

        # Home-Manager
        hmd = "nix build -L .#docs-html && ${
          if pkgs.stdenv.hostPlatform.isDarwin then "open" else "xdg-open"
        } result/share/doc/home-manager/index.xhtml";
        hmt = ''f(){ nix-build -j auto --show-trace --pure --option allow-import-from-derivation false tests -A build."$1"; }; f'';
        hmt-repl = "nix repl --reference-lock-file flake.lock ./tests";
        hmtf = ''f(){ nix build -L --option allow-import-from-derivation false --reference-lock-file flake.lock "./tests#test-$1"; }; f'';
        hmts = ''f(){ nix build -L --option allow-import-from-derivation false --reference-lock-file flake.lock "./tests#test-$1" && nix path-info -rSh ./result; }; f'';
      }
      // lib.optionalAttrs (exoEnabled && pkgs.stdenv.hostPlatform.isDarwin) (onDemandAliases "exo" "exo")
      // lib.optionalAttrs colimaEnabled (onDemandAliases "colima" "colima-default")
      // lib.optionalAttrs (ollamaEnabled && pkgs.stdenv.hostPlatform.isDarwin) (
        onDemandAliases "ollama" "ollama"
      );
    };

    programs = {
      bash.initExtra = posixTokenExports;
      fish.shellInit = fishTokenExports;
      nix-your-shell = mkDefault enabled;
      vinegar.enable = mkDefault (pkgs.stdenv.hostPlatform.isLinux && !isWSL);
      zsh.initContent = posixTokenExports;
    };

    programs.docker-cli.enable = lib.mkDefault (pkgs.stdenv.hostPlatform.isDarwin && cfg.dockerEnable);

    khanelinix = {
      programs = {
        graphical = {
          apps = {
            claude-desktop.enable = mkDefault (cfg.aiEnable && !isWSL);
            codex-desktop.enable = mkDefault (cfg.aiEnable && !isWSL);
          };

          editors = {
            antigravity.enable = mkDefault (cfg.aiEnable && !isWSL);
            # FIXME: broken darwin
            vscode.enable = mkDefault (!isWSL && !pkgs.stdenv.hostPlatform.isDarwin && includes "maximal");
          };
        };

        terminal = {
          shells.powershell.enable = mkDefault cfg.azureEnable;

          editors = {
            # helix = enabled;
            neovim = {
              enable = mkDefault true;
              default = mkDefault true;
            };
          };

          tools = {
            act = mkDefault enabled;
            azure.developmentEnable = mkDefault cfg.azureEnable;
            dotnet.enable = mkDefault cfg.dotnetEnable;
            claude-code.enable = mkDefault cfg.aiEnable;
            codex.enable = mkDefault cfg.aiEnable;
            codexbar.enable = mkDefault cfg.aiEnable;
            antigravity-cli.enable = mkDefault cfg.aiEnable;
            github-copilot-cli.enable = mkDefault cfg.aiEnable;
            gh = mkDefault enabled;
            git-crypt = mkDefault enabled;
            glab = mkDefault enabled;
            go.enable = mkDefault cfg.goEnable;
            jjui = mkDefault enabled;
            jujutsu = mkDefault enabled;
            k9s.enable = mkDefault cfg.kubernetesEnable;
            lazydocker.enable = mkDefault cfg.dockerEnable;
            lazygit = mkDefault enabled;
            lazyworktree = mkDefault enabled;
            mcp.enable = mkDefault cfg.aiEnable;
            oh-my-posh = mkDefault enabled;
            opencode.enable = mkDefault cfg.aiEnable;
            pi-coding-agent.enable = mkDefault cfg.aiEnable;
            t3code.enable = mkDefault cfg.aiEnable;
          };
        };
      };

      services = {
        # Gateway that routes the aiEnable harnesses above. Requires one
        # interactive login per subscription; opt out per host when absent.
        cliproxyapi.enable = mkDefault cfg.aiEnable;

        nix-prune-cache-roots.enable = mkDefault cfg.nixEnable;

        # Linux hosts run the system service instead.
        ollama.enable = mkDefault (cfg.aiEnable && pkgs.stdenv.hostPlatform.isDarwin);
      };
    };

    services.exo = {
      enable = mkDefault (cfg.aiEnable && pkgs.stdenv.hostPlatform.isDarwin);
      environmentVariables = {
        EXO_LIBP2P_NAMESPACE = "khanelinix";
        EXO_MODELS_READ_ONLY_DIRS = lib.concatStringsSep ":" [
          "${config.home.homeDirectory}/.lmstudio/exo-models"
          "${config.home.homeDirectory}/.lmstudio/models"
          "${config.home.homeDirectory}/.cache/lm-studio/models"
        ];
      };
      extraArgs = [
        "--libp2p-port"
        (toString exoLibp2pPort)
      ]
      ++ lib.optionals (hostName == "khanelinix") [
        "--force-master"
      ]
      ++ lib.optionals exoDisableWorker [
        "--no-worker"
      ];
    };

    services.colima = lib.mkIf colimaEnabled {
      enable = true;
      profiles.default = {
        isActive = true;
        isService = true;
        setDockerHost = true;
        settings = {
          arch = "host";
          cpu = osConfig.khanelinix.suites.development.colima.cpu;
          disk = osConfig.khanelinix.suites.development.colima.disk;
          memory = osConfig.khanelinix.suites.development.colima.memory;
          runtime = "docker";
          vmType = "vz";
          mountType = "virtiofs";
          rosetta = true;
          binfmt = true;
          kubernetes.enabled = false;
        };
      };
    };

    launchd.agents = {
      # An idle node polls for peers at about 8% of a core, so start it with
      # `exo-start`.
      exo = lib.mkIf exoEnabled {
        config = {
          StandardOutPath = "${exoLogDir}/exo.out.log";
          StandardErrorPath = "${exoLogDir}/exo.err.log";
        }
        // onDemandAgent;
      };
      # The VM holds memory and rewrites its disk with no containers running,
      # so start it with `colima-start`.
      colima-default = lib.mkIf colimaEnabled { config = onDemandAgent; };
      # Local models are rarely used, so start the server with `ollama-start`.
      ollama = lib.mkIf ollamaEnabled { config = onDemandAgent; };
    };

    # NOTE: Recommended Darwin MLX downloads for LM Studio/exo on 64 GB Apple Silicon:
    # - Agentic coding: mlx-community/Qwen3-Coder-Next-4bit
    # - General reasoning / financial analysis: mlx-community/gpt-oss-20b-MXFP4-Q8
    # - Creative and long-context work: mlx-community/Qwen3.6-35B-A3B-5bit
    home.activation.linkLmStudioExoModels =
      let
        lmStudioModelsDir = "${config.home.homeDirectory}/.lmstudio/models";
        lmStudioExoModelsDir = "${config.home.homeDirectory}/.lmstudio/exo-models";
        lmStudioExoModelLinks = {
          "mlx-community--Qwen3-Coder-Next-4bit" =
            "${lmStudioModelsDir}/lmstudio-community/Qwen3-Coder-Next-MLX-4bit";
          "mlx-community--gpt-oss-20b-MXFP4-Q8" = "${lmStudioModelsDir}/mlx-community/gpt-oss-20b-MXFP4-Q8";
        };
      in
      lib.mkIf exoEnabled (
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          echo >&2 "Linking LM Studio models for exo..."
          $DRY_RUN_CMD mkdir -p "${lmStudioExoModelsDir}"
          ${lib.concatStringsSep "\n" (
            lib.mapAttrsToList (name: target: ''
              if [ -d "${target}" ]; then
                $DRY_RUN_CMD ln -sfn "${target}" "${lmStudioExoModelsDir}/${name}"
              else
                $DRY_RUN_CMD rm -f "${lmStudioExoModelsDir}/${name}"
              fi
            '') lmStudioExoModelLinks
          )}
        ''
      );

  };
}
