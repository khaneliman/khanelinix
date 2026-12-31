{ pkgs }:
pkgs.writeShellApplication {
  name = "desktop-audio";
  runtimeInputs = with pkgs; [
    (import ../../programs/graphical/confirm-notification.nix { inherit pkgs; })
    libnotify
    pulseaudio
    pwvucontrol
    python3
    zenity
  ];
  text = ''
    exec python3 -I ${./scripts/desktop-audio.py} "$@"
  '';
}
