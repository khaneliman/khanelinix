{
  config,
  lib,
  osConfig ? { },
  pkgs,
}:
let
  inherit (lib) mkMerge optionals mkIf;
  syncedCalendarAccounts = lib.filterAttrs (
    _name: account: (account.khal.enable or false) && (account.vdirsyncer.enable or false)
  ) (config.accounts.calendar.accounts or { });
  hasAgendaTooltip =
    (config.khanelinix.programs.terminal.tools.khal.enable or false)
    && (config.khanelinix.services.vdirsyncer.enable or false)
    && syncedCalendarAccounts != { };
  clockModule = if hasAgendaTooltip then "custom/calendar" else "clock";

  # Import module definitions
  calendar-module = import ../modules/calendar.nix {
    inherit config lib pkgs;
  };
  privacy-module = import ../modules/privacy.nix {
    inherit
      config
      lib
      osConfig
      pkgs
      ;
  };
  tailscale-module = import ../modules/tailscale.nix {
    inherit
      config
      lib
      osConfig
      pkgs
      ;
  };
  custom-modules = import ../modules/custom-modules.nix {
    inherit
      osConfig
      config
      lib
      pkgs
      ;
  };
  default-modules = import ../modules/default-modules.nix {
    inherit
      config
      osConfig
      lib
      pkgs
      ;
  };
  group-modules = import ../modules/group-modules.nix {
    inherit config lib osConfig;
    tailscaleEnabled = tailscale-module.enabled;
  };
  hyprland-modules = import ../modules/hyprland-modules.nix {
    inherit
      config
      lib
      osConfig
      pkgs
      ;
  };
  niri-modules = import ../modules/niri-modules.nix { };
  sway-modules = import ../modules/sway-modules.nix {
    inherit config lib;
  };

  # Bar settings generation
  mkBarSettings =
    barType:
    let
      commonAttributes = {
        layer = "top";
        position = "top";
        reload_style_on_change = true;

        margin-top = 10;
        margin-left = 20;
        margin-right = 20;

        modules-left = [
          "custom/power"
        ]
        ++ optionals config.khanelinix.programs.graphical.wms.hyprland.enable [ "hyprland/workspaces" ]
        ++ optionals config.khanelinix.programs.graphical.wms.niri.enable [ "niri/workspaces" ]
        ++ optionals config.khanelinix.programs.graphical.wms.sway.enable [ "sway/workspaces" ]
        ++ [ "custom/separator-left" ]
        ++ optionals config.khanelinix.programs.graphical.wms.hyprland.enable [ "hyprland/window" ]
        ++ optionals config.khanelinix.programs.graphical.wms.niri.enable [ "niri/window" ]
        ++ optionals config.khanelinix.programs.graphical.wms.sway.enable [ "sway/window" ];
      };

      fullSizeModules = {
        modules-right = [
          "group/tray"
          "custom/separator-right"
          "group/stats"
          "custom/separator-right"
          "group/control-center"
        ]
        ++ optionals config.khanelinix.programs.graphical.wms.hyprland.enable [ "hyprland/submap" ]
        ++ optionals config.khanelinix.programs.graphical.wms.sway.enable [ "sway/mode" ]
        ++ [
          "custom/weather"
          clockModule
        ];
      };

      condensedModules = {
        modules-right = [
          "group/control-center"
        ]
        ++ optionals config.khanelinix.programs.graphical.wms.hyprland.enable [ "hyprland/submap" ]
        ++ optionals config.khanelinix.programs.graphical.wms.sway.enable [ "sway/mode" ]
        ++ [
          "custom/weather"
          clockModule
        ];
      };
    in
    mkMerge [
      commonAttributes
      (if barType == "fullSize" then fullSizeModules else condensedModules)
      (mkIf hasAgendaTooltip calendar-module.module)
      privacy-module
      (mkIf tailscale-module.enabled tailscale-module.module)
      (mkIf (config.khanelinix.services.voxtype.enable or false) {
        "custom/voxtype-ai" =
          let
            inherit (config.khanelinix.services.voxtype) ai;
          in
          {
            exec = "${lib.getExe ai.package} status";
            return-type = "json";
            format = "{}";
            interval = "once";
            signal = ai.waybarSignal;
            on-click = "${lib.getExe ai.package} toggle";
            tooltip = true;
          };
      })
      custom-modules
      default-modules
      group-modules
      (mkIf config.khanelinix.programs.graphical.wms.hyprland.enable hyprland-modules)
      (mkIf config.khanelinix.programs.graphical.wms.niri.enable niri-modules)
      (mkIf config.khanelinix.programs.graphical.wms.sway.enable sway-modules)
    ];

  generateOutputSettings =
    outputList: barType:
    builtins.listToAttrs (
      map (outputName: {
        name = outputName;
        value = mkMerge [
          (mkBarSettings barType)
          { output = outputName; }
        ];
      }) outputList
    );
in
# Function signature: takes fullSizeOutputs and condensedOutputs, returns merged settings
{
  fullSizeOutputs,
  condensedOutputs,
}:
mkMerge [
  (generateOutputSettings fullSizeOutputs "fullSize")
  (generateOutputSettings condensedOutputs "condensed")
]
