# Focused native Home Manager rendering, without a host.
{
  nixpkgs,
  homeManager,
  root ? ../.,
  repo ? root,
}:
let
  pkgsBase = import nixpkgs { system = builtins.currentSystem; };
  baseLib = pkgsBase.lib;
  lib = (import (homeManager + "/modules/lib/stdlib-extended.nix") baseLib) // {
    inherit
      (
        (import (repo + "/lib/file") {
          inputs.nixpkgs.lib = baseLib;
          self = root;
        })
      )
      getFile
      ;
    khanelinix = (import (repo + "/lib/module") { inputs.nixpkgs.lib = baseLib; }) // {
      userDir =
        _: _: fallback:
        "/home/fixture/${fallback}";
      theme = {
        wallpaperPath = _: "/home/fixture/wallpaper.png";
        wallpaperTheme = _: "nord";
        wallpaperDir = _: "/home/fixture/wallpapers/";
      };
    };
  };
  # Capture the native render before building; no compositor validation hook runs.
  pkgs = pkgsBase // {
    writeTextFile = args: (pkgsBase.writeTextFile args) // { renderedText = args.text; };
    writeText = name: text: (pkgsBase.writeText name text) // { renderedText = text; };
    writeShellScriptBin =
      name: text: (pkgsBase.writeShellScriptBin name text) // { renderedText = text; };
    khanelinix = {
      codexbar-cli = pkgsBase.hello;
      codexbar-waybar = pkgsBase.hello;
      record-screen = pkgsBase.callPackage (root + "/packages/record_screen/package.nix") {
        writeShellApplication =
          args: (pkgsBase.writeShellApplication args) // { renderedText = args.text; };
      };
    };
  };
  launcherNames = [
    "vicinae"
    "anyrun"
    "walker"
    "sherlock"
    "rofi"
  ];
  mkLaunchers =
    enabled:
    lib.genAttrs launcherNames (name: {
      enable = builtins.elem name enabled;
    });
  graphical = root + "/modules/home/programs/graphical";
  hm = import (homeManager + "/lib") { inherit lib; };
  evaluateWithTools =
    desktopTools: swayEnabled: hyprEnabled: satty: wallpapers:
    (hm.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit lib pkgs;
        inputs.self = repo;
        osConfig = {
          networking.networkmanager.enable = desktopTools;
          services.resolved.enable = !desktopTools;
          services.power-profiles-daemon.enable = desktopTools;
        };
      };
      modules = [
        (graphical + "/wms/niri/binds.nix")
        (graphical + "/wms/sway/apps.nix")
        (graphical + "/wms/sway/binds.nix")
        (graphical + "/wms/hyprland/binds.nix")
        (graphical + "/wms/hyprland/session-recovery.nix")
        (graphical + "/addons/swaync")
        (graphical + "/addons/wlogout")
        (repo + "/modules/home/programs/graphical/screenlockers/swaylock")
        (root + "/modules/home/services/niri-wallpaper-watch")
        (root + "/modules/home/services/hyprpaper")
        {
          options.khanelinix = {
            system.display.layout.outputs = lib.mkOption {
              type = lib.types.listOf lib.types.attrs;
              default = [
                { workspaces = [ 1 ]; }
              ]
              ++ lib.optional desktopTools {
                workspaces = lib.range 2 9;
              };
            };
            suites = lib.mkOption { type = lib.types.attrs; };
            programs.graphical =
              builtins.listToAttrs (
                map
                  (name: {
                    inherit name;
                    value = lib.mkOption { type = lib.types.attrs; };
                  })
                  [
                    "launchers"
                    "wms"
                    "bars"
                  ]
              )
              // {
                addons.satty = lib.mkOption { type = lib.types.attrs; };
              };
            services = {
              voxtype = lib.mkOption { type = lib.types.attrs; };
              sops = lib.mkOption { type = lib.types.attrs; };
            };
            theme = lib.mkOption { type = lib.types.attrs; };
          };
          config = {
            home = {
              username = "fixture";
              homeDirectory = "/home/fixture";
              stateVersion = "25.11";
            };
            khanelinix = {
              suites = {
                social.enable = false;
                business.enable = false;
                wlroots.enable = true;
              };
              programs.graphical = {
                launchers = mkLaunchers [ "rofi" ];
                wms = {
                  niri.enable = true;
                  sway.enable = true;
                  hyprland = {
                    enable = true;
                    startupCommands = [ "notify-send recovered" ];
                  };
                };
                addons = {
                  satty.enable = satty;
                  swaync.enable = true;
                  wlogout.enable = desktopTools;
                };
                screenlockers.swaylock.enable = swayEnabled;
                bars.waybar.resetTimeFormat = "local";
              };
              services = {
                voxtype.enable = false;
                sops.enable = false;
                hyprpaper = {
                  enable = true;
                  monitors = [ ];
                };
                niri-wallpaper-watch = {
                  enable = true;
                  inherit wallpapers;
                };
              };
              theme.wallpaper.lock = "fixture";
            };
            services.swaync.style = lib.mkForce null;
            programs = {
              hyprlock.enable = hyprEnabled;
              waybar = {
                enable = true;
                settings = [ { "custom/power" = (waybar cfg)."custom/power"; } ];
              };
            };
            wayland.windowManager = {
              niri = {
                enable = true;
                package = pkgs.writeShellScriptBin "niri" "exit 1";
                settings._children = map (i: { workspace._args = [ (toString i) ]; }) (lib.range 1 9);
              };
              sway = {
                enable = true;
                checkConfig = false;
                config = {
                  modifier = "Mod4";
                  terminal = "kitty";
                };
              };
              hyprland = {
                configType = "lua";
                systemd.extraCommands = [ "systemctl --user start hyprland-session.target" ];
              };
            };
          };
        }
      ];
    }).config;
  evaluate = evaluateWithTools true;
  cfg = evaluate true true true [ ];
  hyprCallback =
    event:
    builtins.elemAt
      (lib.findFirst (
        handler: builtins.head handler._args == event
      ) null cfg.wayland.windowManager.hyprland.settings.on)._args
      1;
  captureEnv =
    config:
    import (root + "/modules/home/suites/wlroots/capture.nix") {
      inherit config lib;
      pkgs = pkgs // {
        writeShellApplication = app: app.runtimeEnv;
      };
    };
  fallbackWidgets =
    (evaluateWithTools false true true true [ ]).services.swaync.settings.widget-config;
  swaync = {
    inherit (cfg.services.swaync) settings;
    confirmation = lib.getExe (import (graphical + "/confirm-notification.nix") { inherit pkgs; });
    inherit (cfg.home) profileDirectory;
    inherit (cfg.systemd.user.services.swaync.Service) Environment;
    start = builtins.head cfg.systemd.user.services.swaync.Service.ExecStart;
    fallback = builtins.attrNames fallbackWidgets.menubar;
    networkd = fallbackWidgets.menubar."menu#network";
  };
  wallpaperExec =
    (evaluate true true true [
      "/fixture/first wallpaper.png"
      "/fixture/second \"wallpaper\".png"
    ]).systemd.user.services.niri-wallpaper-watch.Service.ExecStart;
  waybar =
    config:
    import (graphical + "/bars/waybar/modules/custom-modules.nix") {
      inherit config lib pkgs;
    };
in
{
  launcherCases = map (
    skip:
    let
      launcher = import (graphical + "/launchers/commands.nix") {
        inherit lib;
        config.khanelinix.programs.graphical.launchers = mkLaunchers (lib.drop skip launcherNames);
      };
    in
    {
      inherit (launcher) appCommands defaultAppCommand dmenuCommand;
    }
  ) (lib.range 0 (builtins.length launcherNames));
  niri = {
    argv = lib.mapAttrs (_: v: lib.toList v.spawn) (
      lib.filterAttrs (_: v: v ? spawn) cfg.wayland.windowManager.niri.settings.binds
    );
    workspaces = lib.filterAttrs (
      _: v: v ? focus-workspace || v ? move-column-to-workspace
    ) cfg.wayland.windowManager.niri.settings.binds;
    kdl = cfg.xdg.configFile."niri/config.kdl".source.renderedText;
    emptyWallpaperUnit = cfg.systemd.user.services ? niri-wallpaper-watch;
    inherit wallpaperExec;
  };
  inherit swaync;
  capture = captureEnv cfg;
  fallbackAnnotator = (captureEnv (evaluate true true false [ ])).CAPTURE_ANNOTATOR;
  recorder = pkgs.khanelinix.record-screen.renderedText;
  shellDerivations = builtins.attrNames (
    builtins.getContext (
      cfg.xdg.configFile."sway/config".source.renderedText
      + lib.concatStrings wallpaperExec
      + builtins.toJSON (hyprCallback "config.reloaded")
      + builtins.toJSON swaync
    )
  );
  sway = {
    binds = cfg.wayland.windowManager.sway.config.keybindings;
    rendered = cfg.xdg.configFile."sway/config".source.renderedText;
    grace = cfg.programs.swaylock.settings.grace;
    startup = cfg.wayland.windowManager.sway.config.startup;
  };
  hyprland = {
    capture = cfg.wayland.windowManager.hyprland.submaps.screenshot.settings.bind;
    levels = lib.filter (
      binding: lib.hasPrefix "XF86" (builtins.head binding._args)
    ) cfg.wayland.windowManager.hyprland.settings.bind;
    wallpaperCallback = hyprCallback "workspace.active";
    recoveryCallback = hyprCallback "config.reloaded";
  };
  wlogout = cfg.xdg.configFile."wlogout/layout".source.renderedText;
  waybarRender = cfg.xdg.configFile."waybar/config".source.value;
  waybarSession =
    let
      sessions = import (graphical + "/bars/waybar/lib/sessions.nix") {
        inherit lib pkgs;
        waybar = pkgs.writeShellScriptBin "waybar" ''
          printf '%s\n' "$WAYBAR_CONFIG_DIR" "$@"
        '';
        configFile = pkgs.writeText "bars.json" ''
          [{
            "modules-left": ["hyprland/window", "niri/window", "sway/window"],
            "modules-right": ["hyprland/submap", "sway/mode", "clock"],
            "group/control-center": {"modules": ["custom/hyprsunset", "bluetooth"]}
          }]
        '';
      };
    in
    (pkgs.linkFarm "test-waybar-session" {
      bin = "${sessions.package}/bin";
      "waybar/sessions" = sessions.configs;
    }).drvPath;
  menus =
    map
      (
        bits:
        let
          c = evaluate (builtins.elemAt bits 0) (builtins.elemAt bits 1) true [ ];
        in
        {
          inherit bits;
          wlogout = (builtins.head c.programs.wlogout.layout).action;
          waybar = (waybar c)."custom/power".menu-actions.lock;
          ashell =
            (import (graphical + "/bars/ashell/helpers.nix") {
              config = c;
              inherit lib pkgs;
            }).lockScript.renderedText;
        }
      )
      [
        [
          true
          true
        ]
        [
          true
          false
        ]
        [
          false
          true
        ]
        [
          false
          false
        ]
      ];
  packages = {
    swaylock = lib.getExe cfg.programs.swaylock.package;
    hyprlock = lib.getExe cfg.programs.hyprlock.package;
    brightnessctl = lib.getExe pkgs.brightnessctl;
    jq = lib.getExe pkgs.jq;
    niri = lib.getExe' cfg.wayland.windowManager.niri.package "niri";
    swaybg = lib.getExe pkgs.swaybg;
    tailscale = lib.getExe pkgs.tailscale;
    wayvnc = lib.getExe pkgs.wayvnc;
    swaync = lib.getExe cfg.services.swaync.package;
    swaync-client = lib.getExe' cfg.services.swaync.package "swaync-client";
    wlogout = lib.getExe cfg.programs.wlogout.package;
    systemctl = lib.getExe' pkgs.systemd "systemctl";
    dbus-update-activation-environment = lib.getExe' pkgs.dbus "dbus-update-activation-environment";
    logger = lib.getExe' pkgs.util-linux "logger";
    networkctl = lib.getExe' pkgs.systemd "networkctl";
    resolvectl = lib.getExe' pkgs.systemd "resolvectl";
    ip = lib.getExe' pkgs.iproute2 "ip";
    nmcli = lib.getExe' pkgs.networkmanager "nmcli";
    busctl = lib.getExe' pkgs.systemd "busctl";
    notify-send = lib.getExe pkgs.libnotify;
    pactl = lib.getExe' pkgs.pulseaudio "pactl";
    zenity = lib.getExe pkgs.zenity;
    grim = lib.getExe pkgs.grim;
    slurp = lib.getExe pkgs.slurp;
    grimblast = lib.getExe pkgs.grimblast;
    wl-copy = lib.getExe' pkgs.wl-clipboard "wl-copy";
    record_screen = lib.getExe pkgs.khanelinix.record-screen;
  };
}
