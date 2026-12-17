{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;

  cfg = config.khanelinix.programs.graphical.wms.niri;

  inherit (config.khanelinix.programs.graphical) launchers;

  # ── NOTE: ───────────────────────────────────────────────────
  # ╭──────────────────────────────────────────────────────────╮
  # │                   Valid modifiers are:                   │
  # ╰──────────────────────────────────────────────────────────╯
  # ╭──────────────────────────────────────────────────────────╮
  # │ Ctrl or Control;                                         │
  # │ Shift;                                                   │
  # │ Alt;                                                     │
  # │ Super or Win;                                            │
  # │ ISO_Level3_Shift or Mod5—this is the AltGr key on        │
  # │ certain layouts;                                         │
  # │ ISO_Level5_Shift: can be used with an xkb lv5 option     │
  # │ like lv5:caps_switch;                                    │
  # │ Mod.                                                     │
  # ╰──────────────────────────────────────────────────────────╯
  # ╭──────────────────────────────────────────────────────────╮
  # │  Mod is a special modifier that is equal to Super when   │
  # │  running niri on a TTY, and to Alt when running niri as  │
  # │ a nested winit window. This way, you can test niri in a  │
  # │ window without causing too many conflicts with the host  │
  # │ compositor's key bindings. For this reason, most of the  │
  # │            default keys use the Mod modifier.            │
  # ╰──────────────────────────────────────────────────────────╯

in
{
  config = mkIf cfg.enable {
    wayland.windowManager.niri.settings.binds =
      let
        enabledLaunchers =
          (lib.optionals launchers.vicinae.enable [
            [
              "vicinae"
              "open"
            ]
          ])
          ++ (lib.optionals launchers.anyrun.enable [ [ "anyrun" ] ])
          ++ (lib.optionals launchers.walker.enable [ [ "walker" ] ])
          ++ (lib.optionals launchers.sherlock.enable [ [ "sherlock" ] ])
          ++ (lib.optionals launchers.rofi.enable [
            [
              "rofi"
              "-show"
              "drun"
            ]
          ]);

        launcherCount = builtins.length enabledLaunchers;

        defaultLauncher = if launcherCount > 0 then builtins.elemAt enabledLaunchers 0 else null;

        altLauncher = if launcherCount > 1 then builtins.elemAt enabledLaunchers 1 else null;

        backupLauncher = if launcherCount > 2 then builtins.elemAt enabledLaunchers 2 else null;

        enabledDmenuLaunchers = lib.flatten [
          (lib.optional launchers.vicinae.enable "vicinae dmenu")
          (lib.optional launchers.anyrun.enable "anyrun --show-results-immediately true")
          (lib.optional launchers.walker.enable "walker --stream")
          (lib.optional launchers.sherlock.enable "sherlock")
          (lib.optional launchers.rofi.enable "rofi -dmenu")
        ];

        dmenuLauncher =
          if enabledDmenuLaunchers == [ ] then "rofi -dmenu" else builtins.elemAt enabledDmenuLaunchers 0;

        wlCopy = lib.getExe' pkgs.wl-clipboard "wl-copy";

        magick = lib.getExe' pkgs.imagemagick "magick";

        lockCommand =
          if config.khanelinix.programs.graphical.screenlockers.swaylock.enable then
            [ (lib.getExe config.programs.swaylock.package) ]
          else
            [
              "loginctl"
              "lock-session"
            ];

        browserCommand = lib.getExe config.programs.firefox.package;
        explorerCommand = "nautilus";
        notificationCommand = [
          "swaync-client"
          "-t"
          "-sw"
        ];
        lookingGlassCommand = "looking-glass-client";

        # vicinae dmenu returns nothing when any entry contains a control
        # character, so strip them (keeping tab) from the previews. cliphist
        # decode only reads the leading id, so the selection is unaffected.
        cliphistCommand = "cliphist list | tr -d '\\000-\\010\\013-\\037\\177' | ${dmenuLauncher} | cliphist decode | ${wlCopy}";

        colorPickerCommand = ''
          color="$(niri msg pick-color | awk '/Hex:/ { print $2 }')" &&
          [ -n "$color" ] &&
          printf '%s' "$color" | ${wlCopy} &&
          ${magick} convert -size 32x32 "xc:$color" /tmp/color.png &&
          notify-send "Color Code:" "$color" -h "string:bgcolor:$color" --icon /tmp/color.png -u critical -t 4000
        '';

        capture = target: action: {
          _props.repeat = false;
          spawn = [
            "desktop-capture"
            target
            action
          ];
        };

        namedWorkspaces = lib.concatMap (output: output.workspaces) (
          config.khanelinix.system.display.layout.outputs or [ ]
        );
        workspaceBinds = lib.mergeAttrsList (
          map (
            ws:
            let
              key = if ws == 10 then "0" else toString ws;
              # Numeric indices are local to an output. App rules use global names.
              target = if lib.elem ws namedWorkspaces then toString ws else ws;
            in
            {
              "Mod+${key}".focus-workspace = target;
              "Ctrl+Alt+${key}".focus-workspace = target;
              "Mod+Ctrl+${key}".move-column-to-workspace = target;
              "Mod+Shift+${key}".move-column-to-workspace = target;
              "Ctrl+Alt+Super+${key}".move-column-to-workspace = target;
            }
          ) (lib.range 1 10)
        );

        launcherBinds =
          lib.optionalAttrs (defaultLauncher != null) {
            "Ctrl+Space" = {
              spawn = defaultLauncher;
              _props.allow-inhibiting = false;
            };
          }
          // lib.optionalAttrs (altLauncher != null) {
            "Alt+Space".spawn = altLauncher;
          }
          // lib.optionalAttrs (backupLauncher != null) {
            "Mod+Space".spawn = backupLauncher;
          };

        pickerBind = {
          "Mod+Shift+P".spawn = [
            "sh"
            "-c"
            colorPickerCommand
          ];
        };

        voxtypeBinds = lib.optionalAttrs config.khanelinix.services.voxtype.enable {
          # Starts or stops in the mode the AI toggle or per-app rules select.
          "F13".spawn = [
            "voxtype-ai"
            "dictate"
          ];
          "Ctrl+Alt+D".spawn = [
            "voxtype-ai"
            "dictate"
          ];
          # Niri has no modal keymaps, so it gets the AI toggle without the
          # per-mode submap.
          "F15".spawn = [
            "voxtype-ai"
            "toggle"
          ];
          "Ctrl+Alt+M".spawn = [
            "voxtype-ai"
            "toggle"
          ];
          "F14".spawn = [
            "voxtype"
            "record"
            "cancel"
          ];
          "Ctrl+Alt+Shift+D".spawn = [
            "voxtype"
            "record"
            "cancel"
          ];
          # Select a corrected dictation, then teach VoxType the fixes.
          "Ctrl+Alt+F".spawn = [
            "voxtype"
            "learn"
            "--from-selection"
          ];
        };
      in
      launcherBinds
      // lib.mapAttrs' (key: command: lib.nameValuePair "Mod+${key}" { spawn = command; }) (
        import ../palette-keys.nix config
      )
      // pickerBind
      // voxtypeBinds
      // lib.mapAttrs (_: key: {
        _props.repeat = key.repeat;
        spawn = [
          "desktop-level"
          key.action
        ];
      }) (import ../level-keys.nix)
      // {
        "Mod+Return".spawn = "kitty";
        "Mod+Shift+Return".spawn = [
          "kitty"
          "zellij"
        ];
        "Mod+B".spawn = browserCommand;
        "Mod+Shift+E".spawn = explorerCommand;
        "Mod+L".spawn = lockCommand;
        "Mod+Shift+M" = {
          _props.repeat = false;
          spawn = [
            "desktop-level"
            "mic"
          ];
        };
        "Mod+N".spawn = notificationCommand;
        "Mod+V".spawn = [
          "sh"
          "-c"
          cliphistCommand
        ];
        "Mod+W".spawn = lookingGlassCommand;

        "Mod+E".spawn = [
          "kitty"
          "yazi"
        ];
        "Mod+T".spawn = [
          "kitty"
          "btop"
        ];

        "Mod+Q".close-window = { };
        "Ctrl+Shift+Q".close-window = { };

        # Keep the same home-row focus keys as Sway and Hyprland.
        "Mod+Alt+H".focus-column-left = { };
        "Mod+Alt+J".focus-window-down = { };
        "Mod+Alt+K".focus-window-up = { };
        "Mod+Alt+L".focus-column-right = { };
        "Alt+Left".focus-column-left = { };
        "Alt+Right".focus-column-right = { };
        "Alt+H".focus-column-left = { };
        "Alt+L".focus-column-right = { };

        # Workspace focus bindings
        "Ctrl+Alt+Down".focus-workspace-down = { };
        "Ctrl+Alt+Up".focus-workspace-up = { };
        "Ctrl+Alt+J".focus-workspace-down = { };
        "Ctrl+Alt+K".focus-workspace-up = { };

        # Move window bindings (using Mod+Shift to avoid conflict with Mod+L lock)
        "Mod+Left".move-column-left = { };
        "Mod+Right".move-column-right = { };
        "Mod+Down".move-column-to-workspace-down = { };
        "Mod+Up".move-column-to-workspace-up = { };

        "Mod+Shift+H".move-column-left = { };
        "Mod+Shift+L".move-column-right = { };
        "Mod+Shift+J".move-column-to-workspace-down = { };
        "Mod+Shift+K".move-column-to-workspace-up = { };

        # Wheel scrolling
        "Mod+WheelScrollDown" = {
          _props.cooldown-ms = 150;
          focus-workspace-down = [ ];
        };
        "Mod+WheelScrollUp" = {
          _props.cooldown-ms = 150;
          focus-workspace-up = [ ];
        };
        "Mod+WheelScrollRight".focus-column-right = { };
        "Mod+WheelScrollLeft".focus-column-left = { };

        "Mod+Ctrl+Shift+K".move-column-to-monitor-up = { };
        "Mod+Ctrl+Shift+J".move-column-to-monitor-down = { };

        "Mod+Page_Down".focus-workspace-down = { };
        "Mod+Page_Up".focus-workspace-up = { };

        "Mod+Ctrl+Page_Down".move-column-to-workspace-down = { };
        "Mod+Ctrl+Page_Up".move-column-to-workspace-up = { };

        "Mod+Comma".consume-or-expel-window-left = { };
        "Mod+Period".consume-or-expel-window-right = { };

        "Mod+R".switch-preset-column-width = { };
        "Mod+Shift+R".switch-preset-window-height = { };

        "Mod+F".maximize-column = { };
        "Mod+Shift+F".fullscreen-window = { };

        "Print" = capture "area" "copy";
        "Alt+Print" = capture "window" "copy";
        "Mod+Print" = capture "screen" "copy";
        "Shift+Print" = capture "area" "save";
        "Alt+Shift+Print" = lib.recursiveUpdate (capture "window" "save") {
          _props.hotkey-overlay-title = "Save active window screenshot and copy it";
        };
        "Mod+Shift+Print" = capture "screen" "save";
        "Ctrl+Alt+Print" = capture "area" "annotate";
        "Ctrl+Print".screenshot._props.show-pointer = false;

        "Mod+S" = {
          _props.repeat = false;
          spawn = [
            "record_screen"
            "options"
          ];
        };
        "Mod+Shift+S" = {
          _props.repeat = false;
          spawn = [
            "record_screen"
            "stop"
          ];
        };

        "Mod+I".spawn = [
          "notify-send"
          "niri"
          "No window inspector configured"
        ];
        "Mod+Shift+Period".spawn = "smile";

        "Ctrl+Shift+B".spawn = [
          "killall"
          "-SIGUSR1"
          ".waybar-wrapped"
        ];

        "XF86AudioPlay".spawn = [
          "playerctl"
          "play-pause"
        ];
        "XF86AudioNext".spawn = [
          "playerctl"
          "next"
        ];
        "XF86AudioPrev".spawn = [
          "playerctl"
          "previous"
        ];
        "XF86AudioStop".spawn = [
          "playerctl"
          "stop"
        ];
      }
      // workspaceBinds;
  };
}
