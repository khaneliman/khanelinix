#!/usr/bin/env bash
# Apply changes even if the overlay server is still starting.
export LC_ALL=C
case "$1" in
brighter | dimmer)
    step=5%+
    [[ $1 != dimmer ]] || step=5%-
    icon=display-brightness-symbolic
    result=$(brightnessctl --class=backlight --machine-readable set "$step")
    IFS=, read -r _ _ _ label _ <<<"$result"
    level=$(awk -v value="${label%\%}" 'BEGIN { print value / 100 }')
    ;;
mic-status)
    result=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@)
    if [[ $result == *'[MUTED]' ]]; then echo true; else echo false; fi
    exit
    ;;
up | down | mute | mic)
    device=@DEFAULT_AUDIO_SINK@
    icon=audio-volume-high-symbolic
    case "$1" in
    up) wpctl set-volume "$device" 2.5%+ ;;
    down) wpctl set-volume "$device" 2.5%- ;;
    mute) wpctl set-mute "$device" toggle ;;
    mic)
        device=@DEFAULT_AUDIO_SOURCE@
        case ${SWAYNC_TOGGLE_STATE:-} in
        true) wpctl set-mute "$device" 1 ;;
        false) wpctl set-mute "$device" 0 ;;
        *) wpctl set-mute "$device" toggle ;;
        esac
        ;;
    esac
    result=$(wpctl get-volume "$device")
    read -r _ level muted <<<"$result"
    if [[ $1 == mic ]]; then
        if [[ $muted == '[MUTED]' ]]; then
            exec swayosd-client --custom-icon microphone-sensitivity-muted-symbolic --custom-message "Mic muted"
        fi
        exec swayosd-client --custom-icon microphone-sensitivity-high-symbolic --custom-message "Mic on"
    elif [[ $muted == '[MUTED]' ]]; then
        exec swayosd-client --custom-icon audio-volume-muted-symbolic --custom-message "Sound muted"
    fi
    label=$(awk -v value="$level" 'BEGIN { printf "%.0f%%", value * 100 }')
    ;;
*) exit 2 ;;
esac
exec swayosd-client --custom-icon "$icon" --custom-progress "$level" --custom-progress-text "$label"
