{
  config,
  lib,

  pkgs,
  osConfig ? { },
  ...
}:
let
  inherit (lib)
    mkIf
    getExe
    getExe'
    mkForce
    ;

  cfg = config.khanelinix.programs.graphical.wms.sway;

  mkStartCommand = lib.khanelinix.uwsmApp osConfig;
in
{
  config = mkIf cfg.enable {
    wayland.windowManager.sway = {
      config =
        let
          swayCfg = config.wayland.windowManager.sway.config;

          getDateTime = getExe (
            pkgs.writeShellScriptBin "getDateTime" /* bash */ ''
              echo $(date +'%Y%m%d_%H%M%S')
            ''
          );

          screenshot-path = "${lib.khanelinix.userDir config "pictures" "Pictures"}/screenshots";
          browser = "${getExe config.programs.firefox.package}";
          explorer = "nautilus";
          notification_center = "${getExe' config.services.swaync.package "swaync-client"}";
          looking-glass = "looking-glass-client";
          screen-locker = "${getExe config.programs.swaylock.package}";
          # TODO: package upstream
          # window-inspector = "swayprop"; # TODO: package upstream
          screen-recorder = "record_screen";
          jq = getExe pkgs.jq;
          voxtype-toggle = "voxtype record toggle";
          voxtype-cancel = "voxtype record cancel";
          voxtype-stop = "voxtype record stop";
          voxtype-learn = "voxtype learn --from-selection";
          listOrFallback = list: fallback: if list == [ ] then fallback else builtins.elemAt list 0;

          # screenshot commands using grim/slurp for sway
          activeGeometry = pkgs.writeShellScript "sway-active-geometry" ''
            swaymsg -t get_tree | ${jq} -er '
              .. | objects | select(.focused == true) | .rect | "\(.x),\(.y) \(.width)x\(.height)"
            '
          '';
          captureActive = ''geometry="$(${activeGeometry})" && grim -g "$geometry"'';
          sway_area_file = ''file="${screenshot-path}/$(${getDateTime}).png" && grim -g "$(slurp)" "$file" && notify-send "Screenshot" "Area saved to $file"'';
          sway_active_file = ''file="${screenshot-path}/$(${getDateTime}).png" && ${captureActive} "$file" && notify-send "Screenshot" "Window saved to $file"'';
          sway_screen_file = ''file="${screenshot-path}/$(${getDateTime}).png" && grim "$file" && notify-send "Screenshot" "Screen saved to $file"'';

          annotationTool =
            if config.khanelinix.programs.graphical.addons.satty.enable then
              "satty --filename -"
            else
              "swappy -f -";
          sway_area_annotate = ''grim -g "$(slurp)" -t ppm - | ${annotationTool}'';
          sway_active_annotate = "${captureActive} -t ppm - | ${annotationTool}";
          sway_screen_annotate = "grim -t ppm - | ${annotationTool}";

          sway_area_clipboard = ''grim -g "$(slurp)" - | wl-copy && notify-send "Screenshot" "Area copied to clipboard"'';
          sway_active_clipboard = ''${captureActive} - | wl-copy && notify-send "Screenshot" "Window copied to clipboard"'';
          sway_screen_clipboard = ''grim - | wl-copy && notify-send "Screenshot" "Screen copied to clipboard"'';

          # utility commands
          color_picker = "grim -g \"$(slurp -p)\" -t ppm - | ${getExe' pkgs.imagemagick "convert"} - -format '%[pixel:p{0,0}]' txt:- | tail -n1 | cut -d' ' -f4 | wl-copy && (${getExe' pkgs.imagemagick "convert"} -size 32x32 xc:$(wl-paste) /tmp/color.png && notify-send \"Color Code:\" \"$(wl-paste)\" -h \"string:bgcolor:$(wl-paste)\" --icon /tmp/color.png -u critical -t 4000)";
          # vicinae dmenu returns nothing when any entry contains a control
          # character, so strip them (keeping tab) from the previews. cliphist
          # decode only reads the leading id, so the selection is unaffected.
          # sway unescapes config arguments once and truncates at \0, so the
          # backslashes are doubled to reach the shell as \000.
          cliphist = "cliphist list | tr -d '\\\\000-\\\\010\\\\013-\\\\037\\\\177' | ${listOrFallback enabledDmenuLaunchers "rofi -dmenu"} | cliphist decode | wl-copy";
          smile = "smile";
          window-inspector = "notify-send 'Window Info' \"$(swaymsg -t get_tree | ${jq} -r '.. | objects | select(.focused == true)')\" -t 5000";

          inherit (config.khanelinix.programs.graphical) launchers;
          enabledLaunchers = lib.flatten [
            (lib.optional launchers.vicinae.enable "vicinae open")
            (lib.optional launchers.anyrun.enable "${getExe config.programs.anyrun.package}")
            (lib.optional launchers.walker.enable "walker")
            (lib.optional launchers.sherlock.enable "sherlock")
            (lib.optional launchers.rofi.enable "rofi -show drun")
          ];

          enabledDmenuLaunchers = lib.flatten [
            (lib.optional launchers.vicinae.enable "vicinae dmenu")
            (lib.optional launchers.anyrun.enable "anyrun --show-results-immediately true")
            (lib.optional launchers.walker.enable "walker --stream")
            (lib.optional launchers.sherlock.enable "sherlock")
            (lib.optional launchers.rofi.enable "rofi -dmenu")
          ];
        in
        {
          keybindings = lib.mkMerge [
            (lib.mkOptionDefault (
              lib.mapAttrs' (key: command: lib.nameValuePair "${swayCfg.modifier}+${key}" "exec ${command}") (
                import ../palette-keys.nix config
              )
            ))
            (lib.mkOptionDefault (
              lib.mapAttrs' (
                name: key:
                lib.nameValuePair "${lib.optionalString (!key.repeat) "--no-repeat "}${name}" "exec desktop-level ${key.action}"
              ) (import ../level-keys.nix)
            ))
            (
              let
                count = builtins.length enabledLaunchers;
              in
              lib.mkOptionDefault (
                (lib.optionalAttrs (count > 0) {
                  "Control+Space" = "exec ${mkStartCommand (builtins.elemAt enabledLaunchers 0)}";
                })
                // (lib.optionalAttrs (count > 1) {
                  "Alt+Space" = "exec ${mkStartCommand (builtins.elemAt enabledLaunchers 1)}";
                })
                // (lib.optionalAttrs (count > 2) {
                  "${swayCfg.modifier}+Space" = "exec ${mkStartCommand (builtins.elemAt enabledLaunchers 2)}";
                })
              )
            )
            (lib.mkOptionDefault {
              "${swayCfg.modifier}+l" = "exec ${screen-locker}";
              "${swayCfg.modifier}+BackSpace" = "exec pkill -SIGUSR1 swaylock || ${screen-locker}";
              "${swayCfg.modifier}+Return" = "exec ${mkStartCommand swayCfg.terminal}";
              "${swayCfg.modifier}+Shift+q" = "kill";

              # "${swayCfg.modifier}+${swayCfg.left}" = "focus left";
              # "${swayCfg.modifier}+${swayCfg.down}" = "focus down";
              # "${swayCfg.modifier}+${swayCfg.up}" = "focus up";
              # "${swayCfg.modifier}+${swayCfg.right}" = "focus right";

              # Additional bindings - Multiple launchers like Hyprland
              # bindings are generated dynamically above based on enabled launchers
              "${swayCfg.modifier}+Shift+Return" = "exec ${mkStartCommand "${swayCfg.terminal} zellij"}";
              "${swayCfg.modifier}+Shift+p" = "exec ${color_picker}";
              "${swayCfg.modifier}+b" = "exec ${mkStartCommand browser}";
              "${swayCfg.modifier}+Shift+e" = "exec ${mkStartCommand explorer}";
              # Background tools - use background slice for monitoring/file management
              "${swayCfg.modifier}+e" = "exec ${mkStartCommand { slice = "b"; } "${swayCfg.terminal} yazi"}";
              "${swayCfg.modifier}+Control+l" = mkForce "exec ${screen-locker} --grace 0";
              "${swayCfg.modifier}+t" = "exec ${mkStartCommand { slice = "b"; } "${swayCfg.terminal} btop"}";
              "--no-repeat ${swayCfg.modifier}+Shift+m" = "exec desktop-level mic";
              "${swayCfg.modifier}+n" = "exec ${notification_center} -t -sw";
              "${swayCfg.modifier}+v" = "exec ${cliphist}";
              "${swayCfg.modifier}+w" = "exec ${mkStartCommand looking-glass}";
              "${swayCfg.modifier}+i" = "exec ${window-inspector}";
              "${swayCfg.modifier}+period" = "exec ${mkStartCommand smile}";

              # Kill window
              "${swayCfg.modifier}+Q" = "kill";

              # File screenshots
              "Print" = "exec ${sway_active_file}";
              "Shift+Print" = "exec ${sway_area_file}";
              "${swayCfg.modifier}+Print" = "exec ${sway_screen_file}";

              # Area / Window screenshots
              "Alt+Print" = "exec ${sway_active_annotate}";
              "Alt+Control+Print" = "exec ${sway_area_annotate}";
              "${swayCfg.modifier}+Alt+Print" = "exec ${sway_screen_annotate}";

              # Clipboard screenshots
              "Control+Print" = "exec ${sway_active_clipboard}";
              "Control+Shift+Print" = "exec ${sway_area_clipboard}";
              "${swayCfg.modifier}+Control+Print" = "exec ${sway_screen_clipboard}";

              # Screen recording
              "${swayCfg.modifier}+Control+Alt+Print" = "exec ${screen-recorder} screen";
              "${swayCfg.modifier}+Control+Alt+Shift+Print" = "exec ${screen-recorder} area";

              # Floating toggle
              "${swayCfg.modifier}+Alt+v" = "floating toggle";
              "${swayCfg.modifier}+p" = "layout tabbed";
              "${swayCfg.modifier}+j" = "split vertical";
              "${swayCfg.modifier}+f" = "fullscreen";

              # Keep Home Manager's Mod+Shift+arrow window movement.
              "Alt+left" = "focus left";
              "Alt+right" = "focus right";
              "Alt+up" = "focus up";
              "Alt+down" = "focus down";
              "${swayCfg.modifier}+Alt+h" = "focus left";
              "${swayCfg.modifier}+Alt+j" = "focus down";
              "${swayCfg.modifier}+Alt+k" = "focus up";
              "${swayCfg.modifier}+Alt+l" = "focus right";

              # Workspace switching
              "Control+Alt+right" = "workspace next";
              "Control+Alt+left" = "workspace prev";
              "Control+Alt+l" = "workspace next";
              "Control+Alt+h" = "workspace prev";

              # Moving to workspace
              "Alt+Shift+Control+right" = "move container to workspace next";
              "Alt+Shift+Control+left" = "move container to workspace prev";

              # Scratchpad
              "${swayCfg.modifier}+Shift+grave" = "move container to scratchpad";
              "${swayCfg.modifier}+grave" = "scratchpad show";

              # Inactive
              "Alt+Shift+grave" = "move container to workspace special:inactive";
              "Alt+grave" = "workspace special:inactive";

              # Monitor focus
              "${swayCfg.modifier}+Alt+up" = "focus output up";
              "${swayCfg.modifier}+Alt+down" = "focus output down";
              "${swayCfg.modifier}+Alt+left" = "focus output left";
              "${swayCfg.modifier}+Alt+right" = "focus output right";

              # Move workspace to monitor
              "Hyper_L+down" = "move workspace to output down";
              "Hyper_L+up" = "move workspace to output up";
              "Hyper_L+left" = "move workspace to output left";
              "Hyper_L+right" = "move workspace to output right";

              XF86AudioMedia = "exec playerctl play-pause";
              XF86AudioPlay = "exec playerctl play-pause";
              XF86AudioStop = "exec playerctl stop";
              XF86AudioPrev = "exec playerctl previous";
              XF86AudioNext = "exec playerctl next";

              # Power management and utility
              "${swayCfg.modifier}+u" = "output * power on";

              # Bar toggle (similar to Hyprland)
              "${swayCfg.modifier}+Shift+b" = "exec pkill -SIGUSR1 waybar || waybar &";

              # Additional workspace navigation similar to Hyprland
              # Note: Sway doesn't support mouse_up/mouse_down bindings like Hyprland
            })
            (lib.mkOptionDefault (
              lib.optionalAttrs config.khanelinix.services.voxtype.enable {
                "F13" = "exec ${mkStartCommand voxtype-toggle}";
                "Ctrl+Alt+d" = "exec ${mkStartCommand voxtype-toggle}";
                "F14" = "exec ${mkStartCommand voxtype-cancel}";
                "Ctrl+Alt+Shift+d" = "exec ${mkStartCommand voxtype-cancel}";
                # Select a corrected dictation, then teach VoxType the fixes.
                "Ctrl+Alt+f" = "exec ${mkStartCommand voxtype-learn}";
              }
            ))
            (lib.mkOptionDefault (
              builtins.listToAttrs (
                builtins.concatLists (
                  builtins.genList (
                    index:
                    let
                      workspace = toString (index + 1);
                      key = toString (lib.mod (index + 1) 10);
                    in
                    [
                      {
                        name = "Control+Alt+${key}";
                        value = "workspace number ${workspace}";
                      }
                      {
                        name = "Control+Alt+Shift+${key}";
                        value = "move container to workspace number ${workspace}";
                      }
                      {
                        name = "Mod4+Shift+${key}";
                        value = "move container to workspace number ${workspace}";
                      }
                    ]
                  ) 10
                )
              )
            ))
            # Additional mode keybindings similar to Hyprland submaps
            (lib.mkOptionDefault {
              "${swayCfg.modifier}+s" = "mode screenshot";
              "${swayCfg.modifier}+x" = "mode system";
              "${swayCfg.modifier}+r" = "mode resize";
              "${swayCfg.modifier}+m" = "mode monitor";
            })

          ];

          modes = {
            voxtype_recording = lib.optionalAttrs config.khanelinix.services.voxtype.enable {
              "F13" = "exec ${mkStartCommand voxtype-toggle}, mode default";
              "Ctrl+Alt+d" = "exec ${mkStartCommand voxtype-toggle}, mode default";
              "F14" = "exec ${mkStartCommand voxtype-cancel}, mode default";
              "Ctrl+Alt+Shift+d" = "exec ${mkStartCommand voxtype-cancel}, mode default";
              "F12" = "exec ${mkStartCommand voxtype-cancel}, mode default";
            };

            voxtype_suppress = lib.optionalAttrs config.khanelinix.services.voxtype.enable {
              "Super_L" = "nop";
              "Super_R" = "nop";
              "Control_L" = "nop";
              "Control_R" = "nop";
              "Alt_L" = "nop";
              "Alt_R" = "nop";
              "Shift_L" = "nop";
              "Shift_R" = "nop";
              # VoxType resets this mode after streaming session teardown.
              "F13" = "exec ${mkStartCommand voxtype-toggle}";
              "Ctrl+Alt+d" = "exec ${mkStartCommand voxtype-toggle}";
              "F14" = "exec ${mkStartCommand voxtype-cancel}";
              "Ctrl+Alt+Shift+d" = "exec ${mkStartCommand voxtype-cancel}";
              "F12" = "exec ${mkStartCommand voxtype-cancel}";
              # Esc keeps the dictated text; cancel rewinds it. Reset directly
              # so Esc exits the mode even when the daemon dies before its
              # teardown reset runs.
              "Escape" = "exec ${mkStartCommand voxtype-stop}, mode default";
            };

            screenshot = {
              "w" = "exec ${sway_active_clipboard}, mode default";
              "a" = "exec ${sway_area_clipboard}, mode default";
              "s" = "exec ${sway_screen_clipboard}, mode default";
              "Shift+w" = "exec ${sway_active_file}, mode default";
              "Shift+a" = "exec ${sway_area_file}, mode default";
              "Shift+s" = "exec ${sway_screen_file}, mode default";
              "Alt+w" = "exec ${sway_active_annotate}, mode default";
              "Alt+a" = "exec ${sway_area_annotate}, mode default";
              "Alt+s" = "exec ${sway_screen_annotate}, mode default";
              "r" = "exec record_screen screen, mode default";
              "Shift+r" = "exec record_screen area, mode default";
              "Escape" = "mode default";
              "Mod4+s" = "mode default";
            };

            system = {
              "l" = "exec wayland-session-stop";
              "r" = "exec systemctl reboot";
              "p" = "exec systemctl poweroff";
              "Escape" = "mode default";
              "Mod4+x" = "mode default";
            };

            resize = {
              "h" = "resize shrink width 10 px or 10 ppt";
              "j" = "resize grow height 10 px or 10 ppt";
              "k" = "resize shrink height 10 px or 10 ppt";
              "l" = "resize grow width 10 px or 10 ppt";
              "left" = "resize shrink width 10 px or 10 ppt";
              "down" = "resize grow height 10 px or 10 ppt";
              "up" = "resize shrink height 10 px or 10 ppt";
              "right" = "resize grow width 10 px or 10 ppt";
              "Escape" = "mode default";
              "Mod4+r" = "mode default";
            };

            monitor = {
              "h" = "focus output left";
              "j" = "focus output down";
              "k" = "focus output up";
              "l" = "focus output right";
              "left" = "focus output left";
              "down" = "focus output down";
              "up" = "focus output up";
              "right" = "focus output right";
              "Shift+h" = "move workspace to output left";
              "Shift+j" = "move workspace to output down";
              "Shift+k" = "move workspace to output up";
              "Shift+l" = "move workspace to output right";
              "Shift+left" = "move workspace to output left";
              "Shift+down" = "move workspace to output down";
              "Shift+up" = "move workspace to output up";
              "Shift+right" = "move workspace to output right";
              "Escape" = "mode default";
              "Mod4+m" = "mode default";
            };
          };
        };
    };
  };
}
