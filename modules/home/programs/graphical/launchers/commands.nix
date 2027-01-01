{
  config,
  lib,
  anyrun ? "anyrun",
}:
let
  inherit (config.khanelinix.programs.graphical) launchers;
  launcher = name: args: dmenu: {
    inherit args dmenu;
    enabled = launchers.${name}.enable;
  };
  rofi = launcher "rofi" [ "rofi" "-show" "drun" ] "rofi -dmenu";
  enabled = builtins.filter (item: item.enabled) [
    (launcher "vicinae" [ "vicinae" "open" ] "vicinae dmenu")
    (launcher "anyrun" [ anyrun ] "anyrun --show-results-immediately true")
    (launcher "walker" [ "walker" ] "walker --stream")
    (launcher "sherlock" [ "sherlock" ] "sherlock")
    rofi
  ];
  preferred = if enabled == [ ] then rofi else builtins.head enabled;
  appArgs = map (item: item.args) enabled;
  dmenuCommand = preferred.dmenu;
in
{
  inherit appArgs dmenuCommand;
  appCommands = map lib.escapeShellArgs appArgs;
  defaultAppCommand = lib.escapeShellArgs preferred.args;

  # Vicinae rejects previews containing control characters. Keep tabs and
  # newlines so cliphist can decode the leading ID of the selected row.
  clipboardCommand =
    wlCopy:
    "cliphist list | tr -d '\\000-\\010\\013-\\037\\177' | ${dmenuCommand} | cliphist decode | ${wlCopy}";
}
