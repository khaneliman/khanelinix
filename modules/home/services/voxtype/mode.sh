#!/usr/bin/env bash
set -eu

# The user manager can retain socket variables from a previous session.
desktop=${XDG_CURRENT_DESKTOP:-${XDG_SESSION_DESKTOP:-}}
if [[ -z $desktop ]]; then
    if [[ -S ${NIRI_SOCKET:-} ]]; then
        desktop=niri
    elif [[ -S ${SWAYSOCK:-} ]]; then
        desktop=sway
    elif [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
        desktop=hyprland
    fi
fi

case ":${desktop,,}:" in
*:hyprland:*)
    # A single Hyprland session can start before the signature is imported.
    exec hyprctl --instance "${HYPRLAND_INSTANCE_SIGNATURE:-0}" dispatch "hl.dsp.submap(\"$1\")"
    ;;
*:sway:*)
    mode=$1
    [[ $mode != reset ]] || mode=default
    exec swaymsg mode "$mode"
    ;;
esac
