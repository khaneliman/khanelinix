{ pkgs }:
pkgs.writeShellApplication {
  name = "desktop-level";
  runtimeInputs = with pkgs; [
    (import ./audio.nix { inherit pkgs; })
    brightnessctl
    gawk
    swayosd
    wireplumber
  ];
  text = builtins.readFile ./scripts/desktop-level.sh;
}
