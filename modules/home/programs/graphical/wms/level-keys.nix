let
  key = action: description: {
    inherit action description;
    repeat = action != "mute" && action != "mic";
  };
in
{
  XF86AudioRaiseVolume = key "up" "Raise volume";
  XF86AudioLowerVolume = key "down" "Lower volume";
  XF86AudioMute = key "mute" "Mute audio";
  XF86AudioMicMute = key "mic" "Mute microphone";
  XF86MonBrightnessUp = key "brighter" "Raise brightness";
  XF86MonBrightnessDown = key "dimmer" "Lower brightness";
}
