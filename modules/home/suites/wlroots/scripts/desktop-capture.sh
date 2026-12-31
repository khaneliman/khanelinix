#!/usr/bin/env bash
set -euo pipefail

target=${1:-}
action=${2:-}
output=${3:-}
if [[ ! $target =~ ^(area|window|screen)$ || ! $action =~ ^(copy|save|annotate)$ ||
    $# -gt 3 || ($# -eq 3 && ($target != screen || -z $output)) ]]; then
    echo "Usage: desktop-capture area|window|screen copy|save|annotate [OUTPUT]" >&2
    exit 2
fi

# Session services can retain another compositor's socket variables.
desktop=${XDG_CURRENT_DESKTOP:-${XDG_SESSION_DESKTOP:-}}
if [[ -z $desktop ]]; then
    desktop="${HYPRLAND_INSTANCE_SIGNATURE:+hyprland:}${SWAYSOCK:+sway:}${NIRI_SOCKET:+niri:}"
fi
matches=()
for name in hyprland sway niri; do
    if [[ :${desktop,,}: == *:"$name":* ]]; then
        matches+=("$name")
    fi
done
if ((${#matches[@]} != 1)); then
    echo "desktop-capture: expected Hyprland, Sway or Niri" >&2
    exit 1
fi
wm=${matches[0]}

case "$wm:$target" in
*:screen)
    if [[ -n $output ]]; then
        [[ $wm == hyprland ]] || exit 2
    else
        output=$(
            case "$wm" in
            hyprland) hyprctl -j monitors ;;
            sway) swaymsg -t get_outputs ;;
            niri) niri msg --json focused-output ;;
            esac | jq -er '
                if type == "array" then .[] | select(.focused) else . end
                | .name | strings | select(length > 0)'
        )
    fi
    capture=(grim -o "$output" -)
    ;;
hyprland:window)
    id=$(hyprctl -j activewindow | jq -er '.stableId | strings | select(length > 0)')
    capture=(grim -T "$id" -)
    ;;
hyprland:area)
    if [[ $CAPTURE_HYPRLAND == hyprshot ]]; then
        capture=(hyprshot -m region --freeze --raw)
    else
        capture=(grimblast --freeze save area -)
    fi
    ;;
*:area)
    geometry=$(slurp) || {
        status=$?
        ((status == 1)) && exit 0
        exit "$status"
    }
    [[ -n $geometry ]] || exit 0
    capture=(grim -g "$geometry" -)
    ;;
sway:window)
    geometry=$(swaymsg -t get_tree | jq -er '
        .. | objects | select(.focused and (has("app_id") or .window or .window_properties))
        | .rect | "\(.x),\(.y) \(.width)x\(.height)"')
    capture=(grim -g "$geometry" -)
    ;;
niri:window)
    niri_msg=(timeout --kill-after=1s 5s niri msg)
    id=$("${niri_msg[@]}" --json focused-window | jq -er '.id | numbers')
    capture=("${niri_msg[@]}" action screenshot-window --id "$id")
    # Niri always copies the PNG, even when saving or annotating.
    if [[ $action == copy ]]; then
        exec "${capture[@]}" --write-to-disk false
    fi
    ;;
esac

pending=
dir=$(mktemp -d --tmpdir="${XDG_RUNTIME_DIR:?}" desktop-capture.XXXXXXXX)
image=$dir/image.png
trap 'rm -f -- "$image" ${pending:+"$pending"}; rmdir -- "$dir"' EXIT
if [[ $wm:$target == niri:window ]]; then
    # Niri writes asynchronously. Removing the private directory on timeout
    # prevents a late write from recreating the screenshot.
    (
        exec < <(exec "${niri_msg[@]}" --json event-stream)
        stream=$!
        trap 'kill "$stream" 2>/dev/null || :' EXIT
        # The initial state confirms the subscription before we request capture.
        read -r _
        "${capture[@]}" --path "$image"
        jq -ne --arg path "$image" 'first(inputs | select(.ScreenshotCaptured.path == $path))' >/dev/null
    )
else
    # Hyprshot forks the producer. Wait for its stdout to close before reading the PNG.
    "${capture[@]}" | cat >"$image"
fi
[[ -s $image ]] || exit 1

case "$action" in
copy)
    wl-copy --type image/png <"$image"
    notify-send Screenshot "${target^} copied to clipboard"
    ;;
save)
    mkdir -p -- "${CAPTURE_DIR:?}"
    pending=$(mktemp --tmpdir="$CAPTURE_DIR" "$(date +%Y%m%d_%H%M%S)_XXXXXX.png")
    cp -- "$image" "$pending"
    file=$pending
    pending=
    notify-send Screenshot "${target^} saved to $file"
    ;;
annotate)
    if [[ $CAPTURE_ANNOTATOR == satty ]]; then
        satty --filename - <"$image"
    else
        swappy -f - <"$image"
    fi
    ;;
esac
