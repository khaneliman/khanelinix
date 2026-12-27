{
  pkgs,
  lib,
  waybar,
  configFile,
}:
let
  # Both the user service and direct launches need the current session, not
  # the list of compositors installed on this host. Honor explicit overrides.
  selectSession = ''
    desktop="''${XDG_CURRENT_DESKTOP:-''${XDG_SESSION_DESKTOP:-}}"
    case ":''${desktop,,}:" in
      *:hyprland:*) session=hyprland ;;
      *:niri:*) session=niri ;;
      *:sway:*) session=sway ;;
      *) session=other ;;
    esac
    # SIGUSR2 rereads this path in-process, across Home Manager generations.
    export WAYBAR_CONFIG_DIR="''${WAYBAR_CONFIG_DIR:-''${XDG_CONFIG_HOME:-$HOME/.config}/waybar/sessions/$session}"
  '';
in
{
  package = pkgs.symlinkJoin {
    name = "waybar-session";
    paths = [ waybar ];
    inherit (waybar) meta;
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/waybar" --run ${lib.escapeShellArg selectSession}
    '';
  };

  configs = pkgs.runCommand "waybar-sessions" { nativeBuildInputs = [ pkgs.jq ]; } ''
    for session in hyprland niri sway other; do
      dir="$out/$session"
      mkdir -p "$dir"
      jq --arg wm "$session" '
        def active:
          if . == "custom/hyprsunset" then $wm == "hyprland"
          elif test("^(hyprland|sway|niri)/") then startswith($wm + "/")
          else true end;
        map((."modules-left", ."modules-center", ."modules-right", (.[] | objects | .modules) | arrays)
            |= map(select(active)))
      ' ${configFile} > "$dir/config"
    done
  '';
}
