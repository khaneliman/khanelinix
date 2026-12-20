#!/usr/bin/env bash
active=false
if systemctl --user is-active --quiet meeting-mode.service; then active=true; fi
case ${1:-${SWAYNC_TOGGLE_STATE:-toggle}} in
status)
    echo "$active"
    exit
    ;;
waybar)
    if [[ $active == true ]]; then echo ""; fi
    exit 0
    ;;
on | true) action=start ;;
off | false) action=stop ;;
toggle)
    action=start
    if [[ $active == true ]]; then action=stop; fi
    ;;
*)
    echo "Usage: meeting-mode [on|off|toggle|status|waybar]" >&2
    exit 2
    ;;
esac

if ! systemctl --user "$action" meeting-mode.service; then
    notify-send --urgency=critical "Meeting mode" "Could not $action meeting mode."
    exit 1
fi
if [[ $action == start && -z ${SWAYNC_TOGGLE_STATE:-} ]]; then exec desktop-audio; fi
