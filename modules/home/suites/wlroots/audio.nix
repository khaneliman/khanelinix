{ pkgs }:
pkgs.writeShellApplication {
  name = "desktop-audio";
  runtimeInputs = with pkgs; [
    pulseaudio
    pwvucontrol
    python3
    zenity
  ];
  text = ''
    exec python3 -I ${./desktop-audio.py} "$@"
  '';
}
