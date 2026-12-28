{
  writeShellApplication,
  pkgs,
  lib,
  wallpapers,
  ...
}:
let
  buildInputs = with pkgs; [
    bc
    coreutils
    jq
    yabai
    skhd
  ];
in
writeShellApplication {
  meta = {
    mainProgram = "yabai-helper";
    platforms = lib.platforms.darwin;
  };

  passthru.updateScript = null;

  name = "yabai-helper";

  derivationArgs.postCheck = ''
    bash ${./tests/create-spaces.sh} "$target"
  '';

  text = ''
    set +o errexit
    set +o nounset
    set +o pipefail

    export PATH="$PATH:${pkgs.lib.makeBinPath buildInputs}"

    toggle_layout() {
      LAYOUT=$(yabai -m query --spaces --space | jq .type)

      if [[ $LAYOUT =~ "bsp" ]]; then
        yabai -m space --layout stack
      elif [[ $LAYOUT =~ "stack" ]]; then
        yabai -m space --layout float
      elif [[ $LAYOUT =~ "float" ]]; then
        yabai -m space --layout bsp
      fi
    }

    opacity_up() {
      OPACITY=$(yabai -m query --windows --window | jq .opacity)
      if [ "$(echo "$OPACITY == 1.0" | bc -l)" -eq 1 ]; then
        yabai -m window --opacity 0.1
      else
        OPACITY=$(echo "$OPACITY" + 0.1 | bc)
        yabai -m window --opacity "$OPACITY"
      fi
    }

    opacity_down() {
      OPACITY=$(yabai -m query --windows --window | jq .opacity)
      if [ "$(echo "$OPACITY == 0.1" | bc -l)" -eq 1 ]; then
        yabai -m window --opacity 1.0
      else
        OPACITY=$(echo "$OPACITY" - 0.1 | bc)
        yabai -m window --opacity "$OPACITY"
      fi
    }

    close_window() {
      FULLSCREEN=$(yabai -m query --windows --window | jq '."is-native-fullscreen"')
      APP=$(yabai -m query --windows --window | jq -r '."app"')
      skhd -k "escape"
      if [[ $FULLSCREEN = "true" ]]; then
        # osascript -l JavaScript -e 'Application("System Events").keystroke("w",{using: ["command down", "shift down"]})'

        if [[ $APP = "Firefox" ]]; then
        	hs -A -c "closeWindow()"
        fi
      else
        skhd -k "shift + cmd - w"
        # yabai -m window --close
      fi
    }

    toggle_border() {
      BORDER=$(yabai -m config window_border)
      if [[ $BORDER = "on" ]]; then
        yabai -m config window_border off
      elif [[ $BORDER = "off" ]]; then
        yabai -m config window_border on
      fi
      yabai -m config window_border
    }

    increase_gaps() {
      GAP=$(yabai -m config window_gap)
      yabai -m config window_gap "$(echo "$GAP" + 1 | bc)"
    }

    decrease_gaps() {
      GAP=$(yabai -m config window_gap)
      yabai -m config window_gap "$(echo "$GAP" - 1 | bc)"
    }

    increase_padding_top() {
      PADDING=$(yabai -m config top_padding)
      yabai -m config top_padding "$(echo "$PADDING" + 1 | bc)"
    }

    increase_padding_bottom() {
      PADDING=$(yabai -m config bottom_padding)
      yabai -m config bottom_padding "$(echo "$PADDING" + 1 | bc)"
    }

    increase_padding_left() {
      PADDING=$(yabai -m config left_padding)
      yabai -m config left_padding "$(echo "$PADDING" + 1 | bc)"
    }

    increase_padding_right() {
      PADDING=$(yabai -m config right_padding)
      yabai -m config right_padding "$(echo "$PADDING" + 1 | bc)"
    }

    increase_padding_all() {
      PADDING_TOP=$(yabai -m config top_padding)
      PADDING_BOTTOM=$(yabai -m config bottom_padding)
      PADDING_LEFT=$(yabai -m config left_padding)
      PADDING_RIGHT=$(yabai -m config right_padding)
      WINDOW_GAP=$(yabai -m config window_gap)

      yabai -m config top_padding "$(echo "$PADDING_TOP" + 10 | bc)"
      yabai -m config bottom_padding "$(echo "$PADDING_BOTTOM" + 10 | bc)"
      yabai -m config left_padding "$(echo "$PADDING_LEFT" + 10 | bc)"
      yabai -m config right_padding "$(echo "$PADDING_RIGHT" + 10 | bc)"
      yabai -m config window_gap "$(echo "$WINDOW_GAP" + 10 | bc)"
    }

    decrease_padding_top() {
      PADDING=$(yabai -m config top_padding)
      yabai -m config top_padding "$(echo "$PADDING" - 1 | bc)"
    }

    decrease_padding_bottom() {
      PADDING=$(yabai -m config bottom_padding)
      yabai -m config bottom_padding "$(echo "$PADDING" - 1 | bc)"
    }

    decrease_padding_left() {
      PADDING=$(yabai -m config left_padding)
      yabai -m config left_padding "$(echo "$PADDING" - 1 | bc)"
    }

    decrease_padding_right() {
      PADDING=$(yabai -m config right_padding)
      yabai -m config right_padding "$(echo "$PADDING" - 1 | bc)"
    }

    decrease_padding_all() {
      PADDING_TOP=$(yabai -m config top_padding)
      PADDING_BOTTOM=$(yabai -m config bottom_padding)
      PADDING_LEFT=$(yabai -m config left_padding)
      PADDING_RIGHT=$(yabai -m config right_padding)
      WINDOW_GAP=$(yabai -m config window_gap)

      yabai -m config top_padding "$(echo "$PADDING_TOP" - 10 | bc)"
      yabai -m config bottom_padding "$(echo "$PADDING_BOTTOM" - 10 | bc)"
      yabai -m config left_padding "$(echo "$PADDING_LEFT" - 10 | bc)"
      yabai -m config right_padding "$(echo "$PADDING_RIGHT" - 10 | bc)"
      yabai -m config window_gap "$(echo "$WINDOW_GAP" - 10 | bc)"
    }

    new_window() {
      APP_TO_OPEN="$1"

      click_menu_bar() {
        osascript -e 'tell application "System Events"' \
        	-e "tell application process \"$APP_TO_OPEN\"" \
        	-e "tell menu 1 of menu bar item 3 of menu bar 1" \
        	-e "click (first menu item whose value of attribute \"AXMenuItemCmdChar\" is \"N\" and value of attribute \"AXMenuItemCmdModifiers\" is $1)" \
        	-e 'end tell' \
        	-e 'end tell' \
        	-e 'end tell'
      }

      RUNNING=$(osascript -e "tell application \"System Events\" to set Appli_Launch to exists (processes where name is \"$APP_TO_OPEN\")")

      if ! [[ $RUNNING = true ]]; then
        if [[ $APP_TO_OPEN = "kitty" ]]; then
        	open -a kitty.app --args -1
        fi
        osascript -e "tell application \"$APP_TO_OPEN\" to launch"
        exit 0
      fi

      osascript -e "tell application \"$APP_TO_OPEN\" to activate"

      if [[ $2 = "stack" ]]; then
        yabai -m window --insert stack
      fi

      if [[ $APP_TO_OPEN = "Code" ]]; then
        click_menu_bar 1
      elif [[ $APP_TO_OPEN = "Firefox" ]]; then
        # HACK: yabai fails to allow firefox window to open running from command line works though
        /Applications/Firefox.app/Contents/MacOS/firefox-bin --new-window
      else
        click_menu_bar 0
      fi
    }

    create_spaces() {
      if [[ $1 == "a" ]]; then
        yabai -m space --create
        yabai -m space last --label "$2"
        if [ -n "$YABAI_WINDOW_ID" ]; then
        	yabai -m window "$YABAI_WINDOW_ID" --space "$2"
        fi
        yabai -m space --focus "$2"
        set_random_wallpaper
        return 0
      fi

      # During DarkWake yabai can return an unfinished list. An unknown count is not zero.
      local spaces count current i needed=$1
      spaces=$(yabai -m query --spaces) || return 1
      count=$(jq -es '
        select(length == 1) | .[0] | arrays
        | select((map(.index) | sort) == [range(1; length + 1)])
        | select(all(.[]; ."is-native-fullscreen" | type == "boolean"))
        | map(select(."is-native-fullscreen" == false)) | length | select(. > 0)
      ' <<< "$spaces") || return 1
      if (( count >= needed )); then
        return 0
      fi

      current=$(jq -e '
        map(select(."has-focus" == true)) | select(length == 1) | .[0].index
      ' <<< "$spaces") || return 1

      for ((i = count + 1; i <= needed; i++)); do
        echo "$i"
        if ! yabai -m space --create || ! yabai -m space --focus "$i"; then
          yabai -m space "$current" --focus
          return 1
        fi
        set_random_wallpaper
      done
      yabai -m space "$current" --focus
    }

    set_wallpaper() {
      osascript -e 'tell application "Finder" to set desktop picture to POSIX file "'"$1"'"'
    }

    wallpaper_files() {
      local search_dir="${wallpapers}/share/wallpapers"
      if [[ -n "''${YABAI_WALLPAPER_THEME:-}" && -d "$search_dir/$YABAI_WALLPAPER_THEME" ]]; then
        search_dir="$search_dir/$YABAI_WALLPAPER_THEME"
      fi
      find "$search_dir" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \) -print0
    }

    set_random_wallpaper() {
      local file
      IFS= read -r -d "" file < <(wallpaper_files | shuf -z -n 1) && set_wallpaper "$file"
    }

    set_wallpapers() {
      command -v yabai >/dev/null || return
      yabai -m space --focus 1
      local file
      while IFS= read -r -d "" file; do
        set_wallpaper "$file"
        yabai -m space --focus next >/dev/null 2>&1 || break
        sleep 0.1
      done < <(wallpaper_files | sort -z)
    }

    get_pixel_color() {

      # Use hammer spoon to get mouse x,y coords
      X=$(hs -A -c "hs.mouse.absolutePosition()['x']")
      Y=$(hs -A -c "hs.mouse.absolutePosition()['y']")

      # Screenshot pixel at mouse coords save to $TMPDIR
      # HEX Dump and grab color
      # NOTE: This will require security and privacy permissions to capture the screen
      # Running against known hexs will not reproduce the same hex though will
      # produce the same color for all intents and purposes. Generally a single
      # Color R G or B will be 1 digit less than the actual.

      COLOR=$(
        screencapture -R "$X","$Y",1,1 -t bmp "$TMPDIR"/pixel_color.bmp
        xxd -p -l 3 -s 54 "$TMPDIR"/pixel_color.bmp |
        	sed 's/\(..\)\(..\)\(..\)/\3\2\1/'
      )

      # Copy Color to Clipboard
      echo "#$COLOR" | pbcopy

      # Use applescript to display a native OS notification
      # TODO: This could be improved with imagemagick and hammerspoon
      osascript -e '
        on run argv
          display notification "#" & item 1 of argv
        end run
      ' "$COLOR"

      skhd -k 'escape'

    }

    cycle_windows() {
      reverse=""
      if [[ $1 != "--reverse" ]]; then
        reverse="| reverse"
      else
        reverse=""
      fi
      yabai -m query --windows --space | jq -re '
        map(select((."is-minimized" != true) and ."can-move" == true))
        | sort_by(.frame.x, .frame.y, ."stack-index", .id)
        '"$reverse"'
        | first as $first
        | map( $first.id, .id )
        | .[]' |
        tail -n +3 |
        xargs -n2 sh -c "echo \"\$1\" \"\$2\"; yabai -m window \"\$1\" --swap \"\$2\"" sh
    }

    float_reset() {
      local window
      while IFS= read -r window; do
        top=$(yabai -m query --windows --window "$window" | jq -re '."is-topmost"')
        floating=$(yabai -m query --windows --window "$window" | jq -re '."is-floating"')

        if $top; then
        	if $floating; then
        		continue
        	fi
        	yabai -m window "$window" --toggle topmost
        fi
      done < <(yabai -m query --windows --space | jq -re '.[].id')
    }

    float_signal() {
      if yabai -m query --windows --window "$1" | jq -e '
        (."is-topmost" | type) == "boolean" and
        (."is-floating" | type) == "boolean" and
        (."is-topmost" != ."is-floating")
      ' >/dev/null; then
        yabai -m window "$1" --toggle topmost
      fi
    }

    set_layer() {
      if yabai -m query --windows --window "$1" | jq -e '."is-floating" == false' >/dev/null; then
        yabai -m window "$1" --layer below
      fi
    }

    auto_stack() {
      NEW_APP=$YABAI_WINDOW_ID
      APP=$(yabai -m query --windows | jq -r --arg app "$1" --argjson id "$NEW_APP" \
        '[.[] | select(.app == $app and .id != $id)][0].id // empty') || return 1
      if [[ -z $APP ]]; then
        return 0
      fi
      yabai -m window "$APP" --stack "$NEW_APP"
    }

    # TODO: revisit and update
    # kuake() {
    #   if [[ $(yabai -m query --windows | jq "[.[]|select(.\"title\"==\"KUAKE\").\"title\"]| length") -eq 0 ]]; then
    #     ${lib.getExe pkgs.wezterm} -1 -T KUAKE -d ~ &
    #     disown
    #     KUAKE_ID=$(yabai -m query --windows | jq ".[]|select(.\"title\"==\"KUAKE\").\"id\"")
    #     return 0
    #   fi
    #
    #   KUAKE_ID=$(yabai -m query --windows | jq ".[]|select(.\"title\"==\"KUAKE\").\"id\"")
    #   KUAKE_SPACE=$(yabai -m query --windows --window "$KUAKE_ID" | jq '."space"')
    #   CURRENT_SPACE=$(yabai -m query --spaces --space | jq '."index"')
    #
    #   if [[ $KUAKE_SPACE -eq $CURRENT_SPACE ]]; then
    #     yabai -m window "$KUAKE_ID" --space scratch
    #     return 0
    #   fi
    #
    #   yabai -m window "$KUAKE_ID" --opacity 0.1 --space "$CURRENT_SPACE" --focus "$KUAKE_ID" --opacity 0.0
    # }

  '';
}
