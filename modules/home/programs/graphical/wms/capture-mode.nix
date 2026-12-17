bind:
let
  screenshot = key: target: [
    (bind "" key "desktop-capture ${target} copy")
    (bind "Shift" key "desktop-capture ${target} save")
    (bind "Alt" key "desktop-capture ${target} annotate")
  ];
in
screenshot "w" "window"
++ screenshot "a" "area"
++ screenshot "s" "screen"
++ [
  (bind "" "o" "record_screen options")
  (bind "" "r" "record_screen screen")
  (bind "Shift" "r" "record_screen area")
  (bind "" "x" "record_screen stop")
]
