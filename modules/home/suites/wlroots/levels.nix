{ pkgs }:
pkgs.writeShellApplication {
  name = "desktop-level";
  runtimeInputs = with pkgs; [
    brightnessctl
    gawk
    swayosd
    wireplumber
  ];
  text = builtins.readFile ./desktop-level.sh;
}
