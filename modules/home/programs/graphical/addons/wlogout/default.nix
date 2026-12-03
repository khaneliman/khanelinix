{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  inherit (pkgs.stdenv.hostPlatform) isLinux;

  cfg = config.khanelinix.programs.graphical.addons.wlogout;
  active =
    config.khanelinix.theme.active or {
      accent = "#7aa2f7";
      background = "#1a1b26";
      border = "#394b70";
      foreground = "#c0caf5";
      surface = "#16161e";
      surfaceRaised = "#292e42";
    };
  bgHex = lib.removePrefix "#" active.background;
  bgChannel = offset: toString (lib.fromHexString (builtins.substring offset 2 bgHex));
  windowBackground = "rgba(${bgChannel 0}, ${bgChannel 2}, ${bgChannel 4}, 0.9)";
  fontFamily = config.khanelinix.fonts.monaspace.families.neon or "MonaspaceNeon NF";
in
{
  options.khanelinix.programs.graphical.addons.wlogout = {
    enable = lib.mkEnableOption "wlogout in the desktop environment";
  };

  config = lib.mkMerge [
    (mkIf cfg.enable {
      assertions = [
        {
          assertion = isLinux;
          message = "wlogout is only available on linux";
        }
      ];
    })
    (mkIf (cfg.enable && isLinux) {
      programs.wlogout = {
        # Wlogout documentation
        # See: https://github.com/ArtsyMacaw/wlogout
        enable = true;
        package = pkgs.wlogout;

        layout = [
          {
            label = "lock";
            action = import (lib.getFile "modules/home/programs/graphical/screenlockers/menu-command.nix") {
              inherit config lib;
            };
            text = "Lock";
            keybind = "l";
          }
          {
            label = "hibernate";
            action = "systemctl hibernate";
            text = "Hibernate";
            keybind = "h";
          }
          {
            label = "logout";
            action = "wayland-session-stop";
            text = "Logout";
            keybind = "e";
          }
          {
            label = "shutdown";
            action = "systemctl poweroff";
            text = "Shutdown";
            keybind = "s";
          }
          {
            label = "suspend";
            action = "systemctl suspend";
            text = "Suspend";
            keybind = "u";
          }
          {
            label = "reboot";
            action = "systemctl reboot";
            text = "Reboot";
            keybind = "r";
          }
        ];
        style = lib.mkDefault /* css */ ''
          * {
            background-image: none;
            font-family: ${fontFamily};
            font-size: 20px;
          }
          window {
            background-color: ${windowBackground};
          }
          button {
            color: ${active.foreground};
            background-color: ${active.surface};
            border-color: ${active.border};
            border-style: solid;
            border-width: 2px;
            background-repeat: no-repeat;
            background-position: center;
            background-size: 15%;
          }

          button:focus,
          button:active,
          button:hover {
            background-color: ${active.surfaceRaised};
            border-color: ${active.accent};
            outline-style: none;
          }

          #lock {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/lock.png"),
              url("/usr/local/share/wlogout/icons/lock.png")
            );
            color: ${active.accent};
          }

          #logout {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/logout.png"),
              url("/usr/local/share/wlogout/icons/logout.png")
            );
            color: ${active.accent};
          }

          #suspend {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/suspend.png"),
              url("/usr/local/share/wlogout/icons/suspend.png")
            );
            color: ${active.accent};
          }

          #hibernate {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/hibernate.png"),
              url("/usr/local/share/wlogout/icons/hibernate.png")
            );
            color: ${active.accent};
          }

          #shutdown {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/shutdown.png"),
              url("/usr/local/share/wlogout/icons/shutdown.png")
            );
            color: ${active.accent};
          }

          #reboot {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/reboot.png"),
              url("/usr/local/share/wlogout/icons/reboot.png")
            );
            color: ${active.accent};
          }
        '';
      };
    })
  ];
}
