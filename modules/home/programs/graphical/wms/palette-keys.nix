config:
let
  vicinae = config.khanelinix.programs.graphical.launchers.vicinae;
in
if vicinae.enable && vicinae.workspacePalette.enable then
  {
    semicolon = "window-actions";
    slash = "desktop-shortcuts";
  }
else
  { }
