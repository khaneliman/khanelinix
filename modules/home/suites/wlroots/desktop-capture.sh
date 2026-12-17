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
    # Niri reports fractional, output-relative positions. Clip before adding the output origin.
    monitor=$(niri msg --json focused-output)
    geometry=$(niri msg --json focused-window | jq -er --argjson monitor "$monitor" '
        def axis($i; $origin; $limit):
            ((.tile_pos_in_workspace_view[$i] | numbers) + (.window_offset_in_tile[$i] | numbers) | round) as $pos
            | (.window_size[$i] | numbers) as $size
            | ([$pos, 0] | max) as $start
            | ([$pos + $size, $limit] | min) as $end
            | select($end > $start)
            | [$origin + $start, $end - $start];
        $monitor.logical as $o | .layout
        | axis(0; $o.x | numbers; $o.width | numbers) as [$x, $w]
        | axis(1; $o.y | numbers; $o.height | numbers) as [$y, $h]
        | "\($x),\($y) \($w)x\($h)"')
    capture=(grim -g "$geometry" -)
    ;;
esac

pending=
image=$(mktemp --tmpdir="${XDG_RUNTIME_DIR:?}" desktop-capture.XXXXXXXX.png)
trap 'rm -f -- "$image" ${pending:+"$pending"}' EXIT
# Hyprshot forks the producer. Wait for its stdout to close before reading the PNG.
"${capture[@]}" | cat >"$image"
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
