{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) getExe;

  cfg = config.khanelinix.services.yabai;
  hmCfg = lib.khanelinix.hmUserConfig config;
  userHome = config.users.users.${config.khanelinix.user.name}.home;

  yabaiPackage = config.services.yabai.package;
  spacesReady = lib.escapeShellArgs [
    (getExe pkgs.python3)
    "-I"
    ./spaces-ready.py
    "/tmp/yabai-sa_${config.khanelinix.user.name}.socket"
  ];
  yabaiConfig = config.services.yabai.config;
  yabaiExtraConfig = config.services.yabai.extraConfig;
  yabaiConfigFile = pkgs.writeScript "yabairc" (
    lib.optionalString (yabaiConfig != { }) (
      lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: value: "yabai -m config ${name} ${toString value}") yabaiConfig
      )
    )
    + lib.optionalString (yabaiExtraConfig != "") ("\n" + yabaiExtraConfig + "\n")
  );
  yabaiStablePath = hmCfg.khanelinix.system.tcc.stableBinaries.yabai.path or null;
  yabaiStartupCommand = ''
    user_name="$USER"
    if [ -z "$user_name" ]; then
      user_name="$(id -un)"
    fi

    if [ -n "$user_name" ]; then
      rm -f "/tmp/yabai_$user_name.lock" "/tmp/yabai_$user_name.socket"
    fi

    exec ${
      lib.escapeShellArgs (
        [ yabaiStablePath ]
        ++ lib.optionals (yabaiConfig != { } || yabaiExtraConfig != "") [
          "-c"
          yabaiConfigFile
        ]
      )
    }
  '';
in
{
  imports =
    map
      (
        option:
        lib.mkAliasOptionModule
          (
            [
              "khanelinix"
              "desktop"
              "wms"
              "yabai"
            ]
            ++ option
          )
          (
            [
              "khanelinix"
              "services"
              "yabai"
            ]
            ++ option
          )
      )
      [
        [ "enable" ]
        [ "debug" ]
        [ "enableScriptingAddition" ]
        [
          "logPaths"
          "stdout"
        ]
        [
          "logPaths"
          "stderr"
        ]
      ];

  options.khanelinix.services.yabai = {
    enable = lib.mkEnableOption "yabai";
    debug = lib.mkEnableOption "debug output";
    enableScriptingAddition = lib.mkEnableOption "the SIP-dependent Yabai scripting addition";
    logPaths = {
      stdout = lib.mkOption {
        type = lib.types.str;
        default = "${userHome}/Library/Logs/yabai/yabai.out.log";
        description = "Path to yabai stdout log file";
      };

      stderr = lib.mkOption {
        type = lib.types.str;
        default = "${userHome}/Library/Logs/yabai/yabai.err.log";
        description = "Path to yabai stderr log file";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = yabaiStablePath != null;
        message = "Yabai requires an embedded Home Manager user for its stable TCC executable.";
      }
    ];

    khanelinix = {

      home.extraOptions = {
        home.shellAliases = {
          restart-yabai = ''launchctl kickstart -k gui/"$(id -u)"/org.nixos.yabai'';
        };

        khanelinix.system.tcc.stableBinaries.yabai.source = getExe yabaiPackage;
      };
    };

    # A concurrent yabai reload can miss dock_did_restart.
    system.activationScripts.postActivation.text = lib.mkIf cfg.enableScriptingAddition ''
      if ! ${spacesReady}; then
        launchctl kickstart system/${config.launchd.daemons.yabai-sa.serviceConfig.Label}
      fi
    '';

    launchd.user.agents.yabai.serviceConfig = {
      StandardErrorPath = cfg.logPaths.stderr;
      StandardOutPath = cfg.logPaths.stdout;
      ProgramArguments = lib.mkIf (yabaiStablePath != null) (
        lib.mkForce [
          "/bin/sh"
          "-c"
          yabaiStartupCommand
        ]
      );
      KeepAlive = lib.mkForce {
        PathState = {
          "/run/current-system/sw/bin/yabai" = true;
        };
      };
      # Without its TCC grant, yabai exits at once and prompts on every launch.
      ThrottleInterval = 60;
      SoftResourceLimits.NumberOfFiles = 1024;
      HardResourceLimits.NumberOfFiles = 4096;
    };

    services.yabai = {
      # Yabai documentation
      # See: https://github.com/koekeishiya/yabai
      enable = true;
      package = pkgs.yabai;
      # Enabling this option requires reduced SIP protections and a matching
      # NVRAM boot argument. Keep the secure nix-darwin default otherwise.
      inherit (cfg) enableScriptingAddition;

      config = {
        debug_output = if cfg.debug then "on" else "off";
        # external_bar = "all:$${BAR_HEIGHT}:0";
        split_type = "auto";
        split_ratio = "0.5";
        auto_balance = "off";
        insert_feedback_color = "0xff${
          lib.removePrefix "#" (hmCfg.khanelinix.theme.active.accent or "#7aa2f7")
        }";
        menubar_opacity = "0.5";

        window_placement = "second_child";
        window_shadow = "float";
        window_opacity = "on";
        active_window_opacity = "1.0";
        normal_window_opacity = "0.9";
        window_animation_duration = "0.0";
        window_origin_display = "focused";
        window_opacity_duration = "0.15";
        # window_topmost off \
        # normal_window_opacity 0.95 \
        # window_animation_duration 0.15

        layout = "bsp";
        top_padding = "20";
        bottom_padding = "10";
        left_padding = "10";
        right_padding = "10";
        window_gap = "10";

        # ['cmd|alt|shift|ctrl|fn']
        mouse_modifier = "cmd";
        mouse_action1 = "move";
        mouse_action2 = "resize";
        mouse_drop_action = "swap";
        focus_follows_mouse = "autoraise";
        mouse_follows_focus = "off";
      };

      extraConfig =
        let
          sketchybar =
            if hmCfg.programs.sketchybar.enable or false then
              lib.attrByPath [ "programs" "sketchybar" "finalPackage" ] pkgs.sketchybar hmCfg
            else
              pkgs.sketchybar;
          inherit (pkgs.khanelinix) yabai-helper;
        in
        /* Bash */ ''
          export YABAI_WALLPAPER_THEME=${lib.escapeShellArg (hmCfg.khanelinix.theme.wallpaper.theme or "")}
          source ${getExe yabai-helper}

          # Set external_bar here in case we launch after sketchybar
          if bar_info=$(${getExe sketchybar} -m --query bar) &&
            bar_height=$(printf '%s\n' "$bar_info" | jq -ers '
              select(length == 1) | .[0].height | numbers | select(. == floor)
              | floor | tostring | select(test("^[1-9][0-9]*$"))
            ')
          then
            yabai -m config external_bar all:"$bar_height":0
          fi

          ${builtins.readFile ./extraConfig}

          # Signal hooks
          ${lib.optionalString cfg.enableScriptingAddition ''
            yabai -m signal --add event=dock_did_restart action="${spacesReady} || sudo yabai --load-sa"
          ''}
          yabai -m signal --add event=window_focused action="${getExe sketchybar} --trigger window_focus"
          yabai -m signal --add event=display_added action="sleep 1 && source ${getExe yabai-helper} && create_spaces 7"
          yabai -m signal --add event=display_removed action="sleep 1 && source ${getExe yabai-helper} && create_spaces 7"
          yabai -m signal --add event=window_created action="${getExe sketchybar} --trigger windows_on_spaces"
          yabai -m signal --add event=window_destroyed action="${getExe sketchybar} --trigger windows_on_spaces"
          yabai -m signal --add app="^Ghostty$" event=window_created action="yabai -m space --layout bsp"
          yabai -m signal --add app="^Ghostty$" event=window_destroyed action="yabai -m space --layout bsp"
          yabai -m signal --add event=window_created app="Code" action="source ${getExe yabai-helper} && auto_stack Code"
          # yabai -m signal --add event=window_created app="Firefox" title!="(— Private Browsing$|^Picture-in-Picture$)" action="source ${getExe yabai-helper} && auto_stack Firefox"
          # yabai -m signal --add event=window_title_changed app="Firefox" title="- noVNC$" action="yabai -m window $WINDOW_ID --toggle native-fullscreen"

          if ! pgrep "Raycast"; then
            open -a Raycast
          fi

          echo "yabai configuration loaded.."
        '';
    };
  };
}
