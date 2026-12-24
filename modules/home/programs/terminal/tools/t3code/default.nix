{
  config,
  lib,
  osConfig ? { },
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.khanelinix.programs.terminal.tools.t3code;
  t3codePatches = import ./patches.nix;
in
{
  options.khanelinix.programs.terminal.tools.t3code = {
    enable = lib.mkEnableOption "T3 Code configuration";
    # The host firewall must also admit the server port on its LAN interface.
    lan = lib.mkEnableOption "T3 Code server LAN and tailnet routes";
  };

  config =
    let
      tailscaleEnabled =
        (osConfig.khanelinix.services.tailscale.enable or false)
        || (osConfig.services.tailscale.enable or false)
        || (config.khanelinix.services.tailscale.enable or false);

      # The system grants what the settings below can only pass on.
      protectEnabled = osConfig.khanelinix.services.t3code.protect.enable or false;

      claudeCodeEnabled = config.programs.claude-code.enable or false;
      claudeProviderSettings = {
        binaryPath = lib.getExe config.programs.claude-code.package;
        homePath = config.programs.claude-code.configDir;
      };
      codexEnabled = config.programs.codex.enable or false;
      codexHome = config.home.sessionVariables.CODEX_HOME or "${config.home.homeDirectory}/.codex";

      githubRoot = config.khanelinix.user.workspaceDirectory;

      worktreeIdleDays = 3;

      overrideT3codeSource =
        package:
        let
          # pnpm 12.9 rejects upstream's lockfile, which applies an `undici@^8`
          # override to a direct `catalog:` dependency. Drop once nixpkgs
          # pnpm_12 reaches the version in upstream's `packageManager`.
          pnpm_12 = (pkgs.callPackage "${pkgs.path}/pkgs/development/tools/pnpm/generic-rust.nix" {
            version = "12.26.0";
            srcHash = "sha256-2tfLwn9otsByuIEozksOVV9f7jcPhIkVveMd6CfkQdc=";
            cargoHash = "sha256-VIwECY9es+86zTHN6nI+E8AakBn+1aB1+U0jbcV2H88=";
          }).overrideAttrs (old: {
            # 12.26 links zstd-sys against the system library through pkg-config.
            buildInputs = old.buildInputs ++ [ pkgs.zstd ];
          });
          pnpm =
            if pkgs.stdenv.hostPlatform.isDarwin then
              pnpm_12.override { nodejs-slim = pkgs.nodejs-slim_24; }
            else
              pnpm_12;
          t3codeArgs = builtins.functionArgs (import "${pkgs.path}/pkgs/by-name/t3/t3code/unwrapped.nix");
          pnpmArg =
            lib.findFirst (name: t3codeArgs ? ${name})
              (throw "t3code package exposes none of pnpm_10, pnpm_11, or pnpm_12")
              [
                "pnpm_12"
                "pnpm_11"
                "pnpm_10"
              ];

          # macOS takes a running app's identity from the bundle that holds
          # its executable, and nixpkgs' bundle only launches the Electron.app
          # in Electron's store path. The app then runs as "Electron" and, at
          # every start, binds `t3code://` to the bundle id all store Electrons
          # share. That binding outranks a scheme the bundle declares, so
          # macOS opens links with a bare Electron. Home Manager copies links
          # that leave a bundle as files, which makes its copy a whole Electron
          # app. Running that copy's Electron gives the app its own identity.
          wholeApp = pkgs.stdenv.hostPlatform.isDarwin && config.targets.darwin.copyApps.enable;
          appName = "T3 Code (Beta)";
          electronArg =
            lib.findFirst (lib.hasPrefix "electron_") (throw "t3code package takes no electron_* argument")
              (builtins.attrNames t3codeArgs);
          electronContents = "${pkgs.${electronArg}}/Applications/Electron.app/Contents";
          appElectron = pkgs.writeShellScriptBin "electron" ''
            electron=${electronContents}
            copied=${lib.escapeShellArg "${config.home.homeDirectory}/${config.targets.darwin.copyApps.directory}/${appName}.app/Contents"}
            version="Frameworks/Electron Framework.framework/Resources/Info.plist"
            # Another generation's copy may hold a different Electron.
            if ${lib.getExe' pkgs.diffutils "cmp"} -s "$copied/$version" "$electron/$version"; then
              electron=$copied
            fi
            exec "$electron/MacOS/Electron" "$@"
          '';
          overrides = {
            ${pnpmArg} = pnpm;
          }
          // lib.optionalAttrs wholeApp { ${electronArg} = appElectron; };
        in
        (package.override overrides).overrideAttrs (
          old:
          let
            t3codeVersion =
              (builtins.fromJSON (builtins.readFile (inputs.t3code + "/apps/desktop/package.json"))).version;
            appInfo = pkgs.writeText "t3code-info.plist" (
              lib.generators.toPlist { escape = true; } {
                CFBundleDisplayName = appName;
                # The app binds its link scheme to this id, and nixpkgs'
                # default contains spaces.
                CFBundleIdentifier = "org.nixos.t3code";
                CFBundleShortVersionString = t3codeVersion;
                CFBundleVersion = t3codeVersion;
                # The app-link schemes upstream's packaged app declares.
                CFBundleURLTypes = [
                  {
                    CFBundleURLName = "T3 Code";
                    CFBundleURLSchemes = [
                      "t3code"
                      "t3code-dev"
                    ];
                  }
                ];
              }
            );
          in
          {
            src = inputs.t3code // {
              name = "source";
            };
            version = t3codeVersion;
            patches = (old.patches or [ ]) ++ t3codePatches;
            # Reject fuzzy matches so upstream context shifts cannot silently
            # place a hunk in a different function.
            patchFlags = (old.patchFlags or [ "-p1" ]) ++ [ "--fuzz=0" ];
            # Drop only nixpkgs 0.1.8's stale vite.config.ts host rewrite and
            # hardcoded SPDX v3.28.0 copy (preBuild below seeds the packaged
            # SPDX version); preserve the rest of old.postPatch, including the
            # Linux T3CODE_BROWSER_PATH wiring from nixpkgs#582335.
            postPatch = builtins.replaceStrings
              [
                ''
                  substituteInPlace apps/web/vite.config.ts \
                    --replace-fail 'const host = explicitHost || "localhost";' \
                                   'const host = explicitHost || "127.0.0.1";'
                ''
                ''
                  mkdir -p .generated/third-party-licenses/spdx/v3.28.0
                  cp ${pkgs.spdx-license-list-data.json}/json/details/*.json \
                    .generated/third-party-licenses/spdx/v3.28.0
                ''
              ]
              [
                ""
                ""
              ]
              (old.postPatch or "");
            pnpmDeps = pkgs.fetchPnpmDeps {
              inherit (old) pname pnpmWorkspaces;
              version = t3codeVersion;
              src = inputs.t3code;
              inherit pnpm;
              fetcherVersion = 5;
              # Large platform binaries (rolldown, esbuild) trip pnpm's 60s
              # default fetch timeout on slow links; the fetch env doesn't
              # affect the fixed-output hash.
              prePnpmInstall = ''
                pnpm config set fetch-timeout 600000
                pnpm config set fetch-retries 5
                pnpm config set network-concurrency 8
              '';
              hash = "sha256-7Jfx1nPJLCVYH431ezaymXhyo4wTHiz/69Ny1UnWQnc=";
            };
            # License generation otherwise downloads SPDX notices during the sandboxed build.
            preBuild = ''
              mkdir -p .generated/third-party-licenses/spdx
              cp -r ${pkgs.spdx-license-list-data.json}/json/details \
                .generated/third-party-licenses/spdx/v${pkgs.spdx-license-list-data.version}
            ''
            + (old.preBuild or "");
            postBuild = (old.postBuild or "") + ''
              ${lib.getExe pkgs.nodejs} ${./prune-node-modules.mjs} "$PWD"
            '';
            postInstall =
              (old.postInstall or "")
              + lib.optionalString wholeApp ''
                app="$out/Applications/${appName}.app/Contents"
                ln -s ${electronContents}/Frameworks "$app"
                ln -s ${electronContents}/MacOS/Electron "$app/MacOS"
                ln -s ${electronContents}/Resources/* "$app/Resources"
                # Electron reads its own keys from the main bundle's Info.plist.
                ${lib.getExe pkgs.python3} - "$app/Info.plist" ${electronContents}/Info.plist \
                  "$app/Info.plist" ${appInfo} <<'EOF'
                import plistlib, sys

                merged = {}
                for path in sys.argv[2:]:
                    with open(path, "rb") as file:
                        merged |= plistlib.load(file)
                with open(sys.argv[1], "wb") as file:
                    plistlib.dump(merged, file)
                EOF
              '';
            # Runtime dependencies contain prebuilt native artifacts. Scanning
            # the JavaScript-heavy closure with Darwin strip costs minutes.
            dontStrip = true;
          }
        );

      t3codePackage =
        let
          overrides = {
            inherit (pkgs) gh;
            inherit (pkgs) git;

            enableClaude = false;
            enableCodex = false;
            enableGit = true;
            enableGitHub = true;
            enableJujutsu = false;
            enableOpencode = false;
          };
        in
        if pkgs.t3code ? unwrapped then
          let
            unwrapped = overrideT3codeSource pkgs.t3code.unwrapped;
          in
          pkgs.t3code.override (
            overrides
            // {
              t3code-unwrapped = unwrapped;
              # The sidecar builds from the same source, and nixpkgs pins the
              # vendor hash of its own release's Cargo.lock.
              t3code-resource-monitor =
                (pkgs.t3code.resourceMonitor.override { t3code-unwrapped = unwrapped; }).overrideAttrs
                  (
                    {
                      cargoHash = "sha256-QartZALjE2BxgfKcV3CJjtG6oSNE/Vcbz2ESx1UrRbk=";
                    }
                    // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
                      # This test compares against macOS's own ps and BSD
                      # date, which the build sandbox does not provide.
                      checkFlags = [
                        "--skip=mac_process_identities::reports_the_same_process_group_and_start_second_as_ps"
                      ];
                    }
                  );
            }
          )
        else
          overrideT3codeSource (pkgs.t3code.override overrides);

      syncProviderSettings = pkgs.writeShellApplication {
        name = "t3code-sync-provider-settings";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
        ];
        text = ''
          settingsPath="$1"
          if [ ! -f "$settingsPath" ]; then
            exit 0
          fi

          temporaryPath=$(mktemp "$settingsPath.XXXXXX")
          trap 'rm -f "$temporaryPath"' EXIT
          jq --slurpfile managed ${
            (pkgs.formats.json { }).generate "t3code-managed-providers.json"
              config.programs.t3code.userSettings.providers
          } \
            -f ${./sync-provider-settings.jq} "$settingsPath" > "$temporaryPath"
          if ! cmp -s "$settingsPath" "$temporaryPath"; then
            mv "$temporaryPath" "$settingsPath"
          fi
        '';
      };

      # Mint a tailnet pairing link on this host or, given an SSH host, on that
      # host's backend. Usage: t3-pair [ssh-host] [t3 pair flags...]
      pairCommand = pkgs.writeShellApplication {
        name = "t3-pair";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          host=
          if [ "$#" -gt 0 ] && [ "''${1#-}" = "$1" ]; then
            host=$1
            shift
          fi

          # t3 rejects a second --label, so add the default only without one.
          case " $* " in
            *" --label "* | *" --label="*) ;;
            *)
              label=$(uname -n)
              set -- "$@" --label "''${label%%.*}"
              ;;
          esac

          if [ -n "$host" ]; then
            # ssh joins arguments into one remote shell command, so quote them.
            exec ssh "$host" t3 pair --tailscale "''${@@Q}"
          fi

          exec t3 pair --tailscale "$@"
        '';
      };

      # Link the environment on an SSH host, so agents here can work there. A
      # link needs a one-time code and expires after 30 idle days, so it cannot
      # be declared. Usage: t3-link <ssh-host> [t3 environment link flags...]
      linkCommand = pkgs.writeShellApplication {
        name = "t3-link";
        runtimeInputs = [ pkgs.gnused ];
        text = ''
          if [ "$#" -eq 0 ] || [ "''${1#-}" != "$1" ]; then
            echo "usage: t3-link <ssh-host> [t3 environment link flags...]" >&2
            exit 64
          fi
          host=$1
          shift

          # `t3 pair` prints the address and the code as one pairing URL.
          pairingUrl=$(${lib.getExe pairCommand} "$host" | sed -n 's/^Pairing URL: //p')
          case $pairingUrl in
            *'/pair#token='*) ;;
            *)
              echo "t3-link: $host printed no pairing URL" >&2
              exit 1
              ;;
          esac

          exec t3 environment link "''${pairingUrl%%/pair#token=*}" \
            --pairing-code "''${pairingUrl##*/pair#token=}" "$@"
        '';
      };

      # Linux only: the in-use check reads process working directories from /proc.
      storageGcCommand = pkgs.writeShellApplication {
        name = "t3code-storage-gc";
        runtimeInputs = [
          pkgs.btrfs-progs
          pkgs.coreutils
          pkgs.findutils
          pkgs.gawk
          pkgs.git
          pkgs.sqlite
          pkgs.util-linux
        ];
        # Prepend the defaults so `t3code-storage-gc --dry-run` previews a run.
        text = ''
          set -- ${
            lib.escapeShellArgs [
              "--t3-home"
              "${config.home.homeDirectory}/.t3"
              "--idle-days"
              (toString worktreeIdleDays)
              "--max-new-file-mib"
              "50"
              "--folder-days"
              "14"
              "--cache-hours"
              "24"
            ]
          } "$@"
        ''
        + builtins.readFile ./storage-gc.sh;
      };
    in
    lib.mkIf cfg.enable {
      home = {
        packages =
          lib.optionals tailscaleEnabled [
            pairCommand
            linkCommand
          ]
          ++ lib.optional pkgs.stdenv.hostPlatform.isLinux storageGcCommand;

        # A paired client must not start a second writer for the service's state.
        activation.t3codeDesktopSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (
          lib.hm.generators.mkImpureConfigMerger {
            inherit pkgs;
            format = "json";
            empty = "{}";
            jqOperation = "$dynamic * $static";
            path = "${config.home.homeDirectory}/.t3/userdata/desktop-settings.json";
            mode = "600";
            reader = "${lib.getExe (pkgs.python3Packages.toPythonApplication pkgs.python3Packages.json5)} --as-json";
            staticSettings = (pkgs.formats.json { }).generate "t3code-desktop-settings" {
              localEnvironmentEnabled = false;
            };
          }
        );

        # Explicit instances shadow legacy providers. Update only Nix-owned
        # fields without creating instances or overriding undeclared GUI enablement.
        activation.t3codeProviderSettings = lib.hm.dag.entryAfter [ "t3codeSettingsActivation" ] ''
          run ${lib.getExe syncProviderSettings} ${lib.escapeShellArg "${config.home.homeDirectory}/.t3/userdata/settings.json"}
        '';

        # Uses the logged-in desktop's keyring over SSH, without screen controls.
        # Usage from another machine: ssh khanelinix t3-repair khanelimac.
        file.".local/bin/t3-repair" = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          source = lib.getExe (pkgs.callPackage ./repair-connection.nix { });
        };
      };

      systemd.user = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        services = {
          # Home Manager's unit runs `t3 serve` directly, so it gets none of
          # what upstream's own service unit sets for the same server.
          t3code = {
            # A server that fails at startup, such as on a migration, would
            # otherwise restart every five seconds without limit.
            Unit = {
              StartLimitIntervalSec = 300;
              StartLimitBurst = 5;
              # A restart stops every running agent turn, so a rebuild leaves
              # the running server alone. Restart it by hand for a new build.
              X-SwitchMethod = "keep-old";
            };
            Service = {
              Environment = lib.optional tailscaleEnabled "PATH=${
                lib.makeBinPath [ pkgs.tailscale ]
              }:${config.home.profileDirectory}/bin:/run/current-system/sw/bin";
              Restart = lib.mkForce "always";
              # Helpers share this cgroup. The default stops the server, and
              # with it every agent, when one of them is OOM-killed.
              OOMPolicy = "continue";
              # Below the manager's other services (200) and the agents
              # (800). Unprotected, a manager can set nothing under its own 100.
              OOMScoreAdjust = if protectEnabled then -900 else 100;
              # Favor the server over the sibling agents slice.
              CPUWeight = 1000;
              IOWeight = 1000;
              # Reclaim takes the agents' unprotected pages first.
              MemoryLow = lib.mkIf protectEnabled "1536M";
            };
          };

          t3code-storage-gc = {
            Unit.Description = "Reclaim storage left by T3 agent runs";
            Service = {
              Type = "oneshot";
              ExecStart = lib.getExe storageGcCommand;
              Nice = 19;
              IOSchedulingClass = "idle";
            };
          };
        };

        timers.t3code-storage-gc = {
          Unit.Description = "Reclaim storage left by T3 agent runs hourly";
          Timer = {
            OnCalendar = "hourly";
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };

      # The server's protection is capped by its ancestors, and Home Manager
      # has no drop-in option for units it does not own.
      xdg.configFile = lib.mkIf protectEnabled {
        "systemd/user/app.slice.d/t3code-protect.conf".text = ''
          [Slice]
          MemoryLow=1536M
        '';
        "systemd/user/init.scope.d/t3code-protect.conf".text = ''
          [Scope]
          MemoryLow=256M
        '';
      };

      launchd.agents.t3code = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        config = {
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/t3code.out.log";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/t3code.err.log";
          EnvironmentVariables = {
            PATH =
              # tailscaled's CLI, on a host that runs it in place of the app.
              lib.optionalString (osConfig.services.tailscale.enable or false) (
                lib.makeBinPath [ osConfig.services.tailscale.package ] + ":"
              )
              + "/Applications/Tailscale.app/Contents/MacOS:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          # As upstream's own agent: restart after any exit, and avoid the
          # throttling launchd applies to a Background job and its children.
          KeepAlive = lib.mkForce true;
          ProcessType = lib.mkForce "Interactive";
        };
      };

      programs.t3code = {
        enable = true;
        package = t3codePackage;
        mutableClientSettings = true;

        server = {
          enable = true;
          # Without --host, --lan binds every interface and advertises only
          # private addresses as routes; pairing auth, not the bind, gates
          # peers. Tailscale Serve still proxies to loopback.
          extraArgs =
            (
              if cfg.lan then
                [ "--lan" ]
              else
                [
                  "--host"
                  "127.0.0.1"
                ]
            )
            ++ [
              "--port"
              "3773"
            ]
            ++ lib.optional tailscaleEnabled "--tailscale-serve"
            ++ [ githubRoot ];

          # Paired desktop clients run no local server, so this covers analytics
          # and gives T3's agent-config discovery the XDG homes that provider
          # homePath settings only pass to spawned turns.
          environmentFile = pkgs.writeText "t3code-server.env" (
            lib.concatLines (
              [ "T3CODE_TELEMETRY_ENABLED=false" ]
              ++ lib.optional codexEnabled "CODEX_HOME=${codexHome}"
              ++ lib.optional claudeCodeEnabled "CLAUDE_CONFIG_DIR=${config.programs.claude-code.configDir}"
            )
          );
        };

        userSettings = {
          addProjectBaseDirectory = githubRoot;
          # Nix owns every provider binary, so upstream version advisories are
          # never actionable. This also gates the remote model-manifest fetch,
          # so new model ids arrive with package updates instead.
          enableProviderUpdateChecks = false;
          snoozeLimitedThreads = true;
          autoResumeLimitedThreads = true;
          branchNamingMode = "semantic";
          removeAgentCreditsOnMerge = true;
          defaultAutoPull = true;
          enableDeviceSupport = true;
          # Compact an idle Claude thread over 200k tokens once it is used
          # again, not just before its prompt cache expires.
          idleCompaction = "onReturn";
          # The hourly sweep keeps each branch and recreates the checkout when
          # its thread resumes. Keep the default keep rule: "tracked-changes"
          # runs `git clean -ffdx` and deletes untracked files before removal.
          storageCleanup = {
            worktreeAfterDays = worktreeIdleDays;
            worktreeSettledAfterDays = 0;
            worktreeOnDelete = true;
            worktreeOnMerge = true;
            browserArtifactsAfterDays = 14;
            logsAfterDays = 14;
          };
          # Keep threads until their PR merges or they are settled manually.
          sidebarAutoSettleAfterDays = null;

          linkedEnvironmentsEnabled = true;
          promptSuggestionsEnabled = true;
          reviewGuidesEnabled = true;
          workflowsEnabled = true;
          fastWorktreeCheckout = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin true;

          defaultModelSelection = lib.mkIf claudeCodeEnabled {
            instanceId = "claudeAgent";
            model = "claude-opus-5-6";
          };
          # Threads that agents and workflows launch use this while the
          # default model's usage limit is exhausted.
          fallbackModelSelection = lib.mkIf codexEnabled {
            instanceId = "codex";
            model = "gpt-6.3-astra";
          };
          # The server owns model favorites. Clients copy their local list to
          # it once and ignore client-settings.json afterward. The activation
          # merge replaces arrays, so this list overwrites GUI edits.
          favorites = [
            {
              provider = "claudeAgent";
              model = "claude-fable-5-2";
            }
            {
              provider = "claudeAgent";
              model = "claude-opus-5-6";
            }
            {
              provider = "codex";
              model = "gpt-6.3-astra";
            }
            {
              provider = "codex";
              model = "gpt-6.2-sol";
            }
            {
              provider = "codex";
              model = "gpt-6-luna";
            }
            {
              provider = "antigravity";
              model = "gemini-4-neon";
            }
            {
              provider = "antigravity";
              model = "gemini-helium";
            }
            {
              provider = "antigravity";
              model = "gemini-pro-orchestrator-neon";
            }
          ];

          providers =
            lib.optionalAttrs codexEnabled {
              codex = {
                # Existing native model IDs and histories must not switch accounts.
                binaryPath = lib.getExe (config.programs.codex.package.direct or config.programs.codex.package);
                homePath = codexHome;
              };
            }
            // lib.optionalAttrs claudeCodeEnabled {
              claudeAgent = claudeProviderSettings;
            }
            // lib.optionalAttrs (config.programs.opencode.enable or false) {
              # The provider defaults to disabled upstream, so a binary path
              # alone leaves it off.
              opencode = {
                enabled = true;
                binaryPath = lib.getExe config.programs.opencode.package;
              };
            }
            // {
              antigravity = {
                enabled = true;
                binaryPath = lib.getExe pkgs.antigravity-cli;
              };
            };

          providerInstances = lib.optionalAttrs claudeCodeEnabled {
            claudeAgent = {
              driver = "claudeAgent";
              enabled = true;
              config = {
                enabled = true;
              }
              // claudeProviderSettings;
            };
          };
        };

        # Merge declared values on activation while preserving undeclared GUI
        # settings.
        clientSettings = {
          boringSidebarEnabled = true;
          chatWidth = "wide";
          effortDisplay = "bars";
          inAppNotificationsEnabled = true;
          loadBalancingEnabled = true;
          mathRenderingEnabled = true;
          notificationMode = "notifications";
          persistComposerContextStrip = true;
          snapShotEnabled = true;
          # Context window meter in the thread details card.
          threadDetailsItems.context = true;
        };
      };
    };
}
