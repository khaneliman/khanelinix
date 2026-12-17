{
  config,
  lib,
  pkgs,

  osConfig ? { },
  ...
}:
let
  inherit (lib.khanelinix) suiteProfileIncludes;

  cfg = config.khanelinix.programs.graphical.launchers.vicinae;
  workspacePalette = cfg.workspacePalette.enable && pkgs.stdenv.hostPlatform.isLinux;
  raycastRev = "fcd7c9490d3e3c5877c063e2088b55ef293fbf91";
  businessIncludes = suiteProfileIncludes config config.khanelinix.suites.business;
  socialIncludes = suiteProfileIncludes config config.khanelinix.suites.social;

  inherit (config.khanelinix.programs.graphical) addons wms;
  inherit (config.khanelinix.programs.terminal) emulators tools;

  runSeparately = lib.optionalString tools.run-as-service.enable "run-as-service ";
  recordScreen = lib.getExe pkgs.khanelinix.record-screen;
  jq = lib.getExe pkgs.jq;

  mkScript = name: title: body: {
    name = "vicinae/scripts/workspace/${name}.sh";
    value = {
      executable = true;
      text = ''
        #!${lib.getExe pkgs.bash}
        # @vicinae.schemaVersion 1
        # @vicinae.title ${title}
        # @vicinae.mode silent
        # @vicinae.packageName Workspace

        set -euo pipefail
        ${body}
      '';
    };
  };

  desktopScripts =
    let
      desktop = import ../../desktop-actions.nix {
        inherit
          config
          lib
          osConfig
          pkgs
          ;
      };
      client = lib.getExe' config.services.swaync.package "swaync-client";
      launch =
        name: title: command:
        mkScript name title "exec ${runSeparately}${command}";
    in
    map (item: launch item.name item.label item.command) desktop.settings
    ++ map (
      p: mkScript "power-profile-${p.mode}" "Power profile: ${p.label}" "exec ${p.command}"
    ) desktop.power
    ++ [
      (launch "find-window" "Find window" "window-actions")
      (launch "move-window" "Move window to display" "window-actions move")
      (launch "rescue-window" "Rescue window to current workspace" "window-actions rescue")
      (launch "keyboard-shortcuts" "Keyboard shortcuts" "desktop-shortcuts")
      (launch "systemd-services" "Search system and user services (isd)"
        "${lib.getExe pkgs.kitty} ${lib.getExe pkgs.isd}"
      )
    ]
    ++ lib.optionals config.services.swaync.enable [
      (mkScript "notifications" "Toggle notification center" "exec ${client} -t -sw")
      (mkScript "do-not-disturb" "Toggle Do Not Disturb" "exec ${client} -d -sw")
    ]
    ++ lib.optional config.khanelinix.suites.wlroots.enable (
      mkScript "microphone" "Toggle microphone mute" "exec desktop-level mic"
    )
    ++ lib.optional (config.khanelinix.suites.wlroots.enable && config.services.swaync.enable) (
      launch "meeting-mode" "Toggle meeting mode" "meeting-mode"
    );

  screenshot = niriAction: hyprshotArgs: swayCapture: ''
    ${lib.optionalString wms.niri.enable ''
      if [[ -n ''${NIRI_SOCKET:-} ]]; then
        exec niri msg action ${niriAction}
      fi
    ''}
    ${lib.optionalString wms.hyprland.enable ''
      if [[ -n ''${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
        exec hyprshot --clipboard-only ${hyprshotArgs}
      fi
    ''}
    ${lib.optionalString wms.sway.enable ''
      if [[ -n ''${SWAYSOCK:-} ]]; then
        ${swayCapture}
        exit
      fi
    ''}
    echo "No supported Wayland compositor is running" >&2
    exit 1
  '';

  captureScripts = [
    (mkScript "screenshot-area" "Screenshot Area" (
      screenshot "screenshot --show-pointer false" "-m region --freeze" ''
        geometry=$(slurp)
        grim -g "$geometry" - | wl-copy
      ''
    ))
    (mkScript "screenshot-window" "Screenshot Window" (
      screenshot "screenshot-window --write-to-disk false" "-m window -m active" ''
        geometry=$(swaymsg -t get_tree | ${jq} -er '
          .. | objects | select(.focused == true) | .rect | "\(.x),\(.y) \(.width)x\(.height)"
        ')
        grim -g "$geometry" - | wl-copy
      ''
    ))
    (mkScript "screenshot-screen" "Screenshot Screen" (
      screenshot "screenshot-screen --write-to-disk false" "-m output -m active" "grim - | wl-copy"
    ))
    (mkScript "record-area" "Record Area" "exec ${runSeparately}${recordScreen} area")
    (mkScript "record-screen" "Record Screen" "exec ${runSeparately}${recordScreen} screen")
    (mkScript "record-stop" "Stop Recording" "exec ${runSeparately}${recordScreen} stop")
  ];

  limuxLayouts = emulators.limux.enable && emulators.limux.layouts.enable;
  ensureLimux = ''
    ensure_limux() {
      limux list-workspaces >/dev/null 2>&1 && return
      # The layout helpers need the GUI's control socket, even on a cold launch.
      ${
        if tools.run-as-service.enable then "run-as-service limux" else "limux </dev/null >/dev/null 2>&1 &"
      }
      for _ in {1..50}; do
        limux list-workspaces >/dev/null 2>&1 && return
        sleep 0.1
      done
      echo "Limux did not open its control socket" >&2
      return 1
    }
    ensure_limux
  '';
  sessionScripts =
    lib.optional limuxLayouts (
      mkScript "system-workspace" "Open System Workspace" ''
        ${ensureLimux}
        limux-workspace --layout system
        exec limux activate
      ''
    )
    ++
      lib.optional (limuxLayouts && emulators.kitty.enable && tools.fzf.enable && tools.zoxide.enable)
        (
          mkScript "project-workspace" "Open Project Workspace" ''
            ${ensureLimux}
            exec ${runSeparately}kitty -- ${lib.getExe pkgs.bash} -c 'limux-pick && exec limux activate'
          ''
        )
    ++
      lib.optional (emulators.kitty.enable && tools.sesh.enable && tools.tmux.enable && tools.fzf.enable)
        (
          mkScript "tmux-session" "Open Tmux Session" ''
            exec ${runSeparately}kitty -- ${lib.getExe pkgs.bash} -o pipefail -c '
              session=$(sesh list | fzf) || exit
              exec sesh connect -- "$session"
            '
          ''
        )
    ++ lib.optional addons.wlogout.enable (
      mkScript "session-power-menu" "Session Power Menu" "exec wlogout"
    );

  # isWSL = osConfig.khanelinix.archetypes.wsl.enable or false;

  extensionOverrides = {
    # Upstream added a Windows-only Rust helper; `ray build` invokes
    # `cargo xwin` in release mode on non-Windows hosts and hangs in Nix's
    # builder PTY. Strip the Windows branch so macOS builds cleanly.
    browser-tabs =
      drv:
      drv.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/utils/browser-utils.ts \
            --replace-fail 'import * as windowsUtils from "./windows-utils";' "" \
            --replace-fail 'const utils = process.platform === "win32" ? windowsUtils : appleScriptUtils;' 'const utils = appleScriptUtils;'
          rm -rf src/utils/windows-utils.ts rust
        '';
      });
  };

  mkRaycastExtension =
    {
      name,
      sha256,
      npmDepsHash,
    }:
    (extensionOverrides.${name} or lib.id) (
      config.lib.vicinae.mkRayCastExtension {
        inherit name sha256 npmDepsHash;
        rev = raycastRev;
      }
    );
in
{
  options.khanelinix.programs.graphical.launchers.vicinae = {
    enable = lib.mkEnableOption "vicinae in the desktop environment";
    workspacePalette.enable = lib.mkEnableOption "Vicinae desktop, capture and session commands";
  };

  config = lib.mkIf cfg.enable {
    home.packages = lib.optionals workspacePalette [
      (pkgs.writeShellScriptBin "window-actions" ''
        exec ${lib.getExe pkgs.python3} -I ${./window-actions.py} "$@"
      '')
      (import ./shortcuts.nix { inherit config lib pkgs; })
    ];

    xdg.dataFile = lib.mkIf workspacePalette (
      builtins.listToAttrs (
        lib.optionals (wms.hyprland.enable || wms.niri.enable || wms.sway.enable) (
          desktopScripts ++ captureScripts
        )
        ++ sessionScripts
      )
    );

    programs.vicinae = {
      enable = true;
      package = pkgs.vicinae;

      # NOTE: Use `nix run .#update-vicinae-extensions` to refresh these pins.
      extensions = map mkRaycastExtension (
        [
          {
            name = "base64";
            sha256 = "sha256-+dbyJbgzae1YxEdM8SMSFqtaRItZmiFUtXY/10LvO40=";
            npmDepsHash = "sha256-iSDRqJ2TBopwcxU7xWTtbItqTOTkkQ5pBj18/KdTe00=";
          }
          {
            name = "browser-bookmarks";
            sha256 = "sha256-NGQo8QGdnLrGmv6R98xTmVMHIHQPlG1OITx00OIRRF4=";
            npmDepsHash = "sha256-8bUvTIw4azTIxx90iNrQXZB9NiV4+LCU3NB/7pJ8iL8=";
          }
          {
            name = "browser-history";
            sha256 = "sha256-5NRTbumgIoOtsPjXkvE7Px5VXDEPe8bbArOnWoC9BiA=";
            npmDepsHash = "sha256-80jpgHcGAirgk/+UOfVpFF0t54yVqIWoIc3rWSyUKEE=";
          }
          {
            name = "calendar";
            sha256 = "sha256-/WWHDM6KtEbA9B/DumX6hvqfIvyLENmoy5e3o0hanZA=";
            npmDepsHash = "sha256-FeVPsE9dl0YCNA0rQfHGsuzxZYz++AGZCCnWVxwq2pY=";
          }
          {
            name = "cheatsheets";
            sha256 = "sha256-tRfJnkApYhVkHSVBv+8gpoLztFjy4cSNmHraX5L71Go=";
            npmDepsHash = "sha256-t+wrIbqncJtVdZ7Xhm08+24q2RbmtTIq3h7W0VrbbBQ=";
          }
          # FIXME: hangs forever
          # "color-picker"
          {
            name = "conventional-commits";
            sha256 = "sha256-RL7XkKGyBJSnFJdlipCvkFS3dftvL4Hhh0IucBQwJzE=";
            npmDepsHash = "sha256-NuobOuIHjLMPCDFC7QSfd93EziVDPRzmHw4ubnZri6A=";
          }
          {
            name = "dad-jokes";
            sha256 = "sha256-QCwvNnDeDDmYqwZdE7EhG5oNoUXTIIDjG7kJ88AtSgo=";
            npmDepsHash = "sha256-M0KnAywjoPZ1aBj4rvDSaHqn1/bfgMBPcTaDxY7ZD+I=";
          }
          {
            name = "gif-search";
            sha256 = "sha256-OxvtxAN51J4F1qtfiQl7OerFoeEa3MgJQK9I+lbU7U4=";
            npmDepsHash = "sha256-jDILjv/0Jo/nwJdVtLvYNz2NRf7dJPJ702W+wyzDDN0=";
          }
          {
            name = "tldr";
            sha256 = "sha256-l/AYLr/334zf9G0Ekuoqrdqg9+VYesW60TxgsZY7tpk=";
            npmDepsHash = "sha256-1Ikrwg6uxlIgHCXATo/NfEVXdJe8X2PQCl1JBHKYE1Y=";
          }
          {
            name = "weather";
            sha256 = "sha256-ORh+sNmkFnc9is6EDk26tCUx0ND8jeBIy7PkuRjUq1o=";
            npmDepsHash = "sha256-CIErEgKvN2fCAYtr8rIsmyWTF9ez1k+ozyF7/HSAM9g=";
          }
          {
            name = "window-walker";
            sha256 = "sha256-j9SOoba2kBzFghUsheE3YIVeA7Uc14hY65wJeR2vc+4=";
            npmDepsHash = "sha256-Q1fhravulb124cOIg/bmapcr3X+rjeUv9/QcVSJ/Jps=";
          }
          {
            name = "world-clock";
            sha256 = "sha256-7dwksSXGUMo2lxutBsooW0zBHDop0p3mM/Amevd4uEc=";
            npmDepsHash = "sha256-npNuSN8qSvxhhonV6FCeSC17uRBN152pLBPTWy3FMBA=";
          }
          # FIXME: broken extension candidates (build/runtime issues in CI)
          # npm error path /build/bitwarden/node_modules/electron
          # npm error RequestError: getaddrinfo EAI_AGAIN github.com
          # npm error     at GetAddrInfoReqWrap.onlookupall [as oncomplete] (node:dns:122:26)
          # "bitwarden"
          # FIXME: broken extension candidates (build/runtime issues in CI)
          # /build/claude/node_modules/.bin/ray: line 36: curl: command not found
          # /build/claude/node_modules/.bin/ray: line 71: /build/claude/node_modules/@raycast/api/bin/linux/ray: No such file or directory
          # "claude"
        ]
        # FIXME: broken extension candidates (build/runtime issues in CI)
        # /build/postman/node_modules/.bin/ray: line 30: curl: command not found
        # /build/postman/node_modules/.bin/ray: line 65: /build/postman/node_modules/@raycast/api/bin/linux/ray: No such file or directory
        # ++ lib.optional (config.khanelinix.suites.development.enable && !isWSL) {
        #   name = "postman";
        #   sha256 = "";
        # }
        # FIXME: broken extension candidates (build/runtime issues in CI)
        # cp: missing destination file operand after '/nix/store/big3djc5djq0lgx3xi00ygwbmd22jnxk-visual-studio-code-recent-projects/'
        # ++ lib.optional config.khanelinix.programs.graphical.editors.vscode.enable {
        #   name = "visual-studio-code-recent-projects";
        #   sha256 = "";
        # }
        ++ lib.optional config.khanelinix.programs.terminal.emulators.warp.enable {
          name = "warp";
          sha256 = "sha256-mNUEpYtQ4oZo+RoCq8G4cnM5bHCKnFE2y0j8+cY+5iA=";
          npmDepsHash = "sha256-L1g9vI0NyfyZmbe/udGFRI4EJmM3f6dptXaYsv/s52I=";
        }
        ++ lib.optional config.khanelinix.suites.business.enable {
          name = "1password";
          sha256 = "sha256-GFcM/booiuBzv889ohW3mTYZc+omg3myc8WW9B4JV1s=";
          npmDepsHash = "sha256-XHYgUJQivEr3C6dfHprqV0ogKVeXb9PFvDkck7B7NPs=";
        }
        ++ lib.optional (config.khanelinix.suites.business.enable && businessIncludes "maximal") {
          name = "slack";
          sha256 = "sha256-ymqwYUhKm1YduEhrqGqBkOzwXifs6nibwbUUYD1feLo=";
          npmDepsHash = "sha256-QOXMCwC0Q/XRUPY28tvMrj40NZr9KXujXGCdjaOqGFM=";
        }
        ++ lib.optionals config.khanelinix.suites.development.enable [
          {
            name = "github";
            sha256 = "sha256-uS5vF6cNigbAKu3e3NcekVf0B/gYsEkVPOazVhCHaWw=";
            npmDepsHash = "sha256-13UHfRDIONHOJwdAK/ifj/qsdd1VVBqP13RQnoTEOsU=";
          }
          {
            name = "gitlab";
            sha256 = "sha256-tAiUxu+T9BIA7YfOoBvF46AynGgt/KVV9M3UQcKXvKQ=";
            npmDepsHash = "sha256-uJRtt1fbNmRfiVgWIlYHrtiJ8BIV4koAVAW1oUvBG2s=";
          }
        ]
        ++ lib.optional config.khanelinix.suites.development.dockerEnable {
          name = "docker";
          sha256 = "sha256-i86tVpP0JiuTXu/jdDFnvCyRQJo+g6LkVYynLzB20wo=";
          npmDepsHash = "sha256-Vo+XaoGIdM15YmcG95Kjy2Yf6qUvg0FyL8Xb6EXkqYY=";
        }
        ++ lib.optionals (config.khanelinix.suites.social.enable && socialIncludes "maximal") [
          {
            name = "telegram";
            sha256 = "sha256-mhEu2FQzdkE1a1oa++DoijZM5t6KOv49JpfDdRb8qec=";
            npmDepsHash = "sha256-URkcjLmqb9MmqVKVJldbc/shBWtgKSOluw28wLpJisU=";
          }
          {
            name = "twitch";
            sha256 = "sha256-uuvNBfzwWGJg8pJeAT0xZh9j1MhSGXEoKlEeN5CbkdM=";
            npmDepsHash = "sha256-Hlxbnk1q6prW4vWCViG2d+nZB2MRwxiI0oaKZNZw10Y=";
          }
        ]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin (
          [
            {
              name = "brew";
              sha256 = "sha256-X+vfP6bNf68ZBaq2nwgLJNRu6Eo3c28kKwJnpKirOwc=";
              npmDepsHash = "sha256-YB8B6JRuNytd+zSlPd7y3QrQKp3gj+CXM+Qm/mXXa7Q=";
            }
            {
              name = "browser-tabs";
              sha256 = "sha256-Q8WNMJER4sBCLhEbn4YDCT4aBvWaOQzLq4ov/Nz+cp8=";
              npmDepsHash = "sha256-fJDO/BCJfyVMgeE6nKMqp88VzW0dATG4Q/Oql5p5Q2E=";
            }
          ]
          ++ lib.optional config.khanelinix.programs.graphical.wms.aerospace.enable {
            name = "aerospace";
            sha256 = "sha256-SGge6J4/19lMkqhp+322r/z0FrPo9gPJWYdNZkVu/EI=";
            npmDepsHash = "sha256-h1kWaY1wSx/mIjcNmN8qqEnbonFhKBC+hI9jpRzozy8=";
          }
        )
      );

      systemd = {
        enable = true;
      };

      settings = {
        "$schema" = "https://vicinae.com/schemas/config.json";
        fallbacks = [ ];
        search_files_in_root = false;
        providers.files.preferences = {
          autoIndexing = false;
          paths = "";
          excludedPaths = config.home.homeDirectory;
          watcherPaths = "";
        };
        providers.applications.preferences.launchPrefix = lib.optionalString pkgs.stdenv.hostPlatform.isLinux (
          lib.khanelinix.uwsmApp osConfig ""
        );
      };
    };

    systemd.user.services.vicinae = lib.mkIf config.programs.vicinae.systemd.enable {
      Unit = {
        After = lib.mkAfter [ "xdg-desktop-portal.service" ];
        Wants = [ "xdg-desktop-portal.service" ];
      };

      Service = {
        KillMode = lib.mkForce "control-group";
        TimeoutStopSec = "10s";
      };
    };
  };
}
