#!/usr/bin/env bash
source "$1"
set -e

yabai() {
    if [[ $* == '-m query --spaces' ]]; then
        printf '%s\n' "$reply"
    else
        calls+="<$*>"
    fi
    [[ $* != "$fail_on" ]]
}

set_random_wallpaper() { calls+='<wallpaper>'; }

check() {
    local reply=$1 fail_on=${3:-} calls='' status=0
    create_spaces 7 || status=$?
    [[ $status:$calls == "$2" ]] || {
        printf 'For %s expected %s, got %s:%s\n' "$reply" "$2" "$status" "$calls" >&2
        exit 1
    }
}

desktops=$(jq -nc '[range(1;9) | {index: ., "has-focus": (. == 2), "is-native-fullscreen": false}]')
six=$(jq -c '.[:6]' <<<"$desktops")
check '[' '1:'
check '' '1:'
check '[]' '1:'
check "$six" '1:' '-m query --spaces'
check "$six $six" '1:'
check "$(jq 'del(.[0]."is-native-fullscreen")' <<<"$six")" '1:'
check "$(jq '.[]."is-native-fullscreen" = true' <<<"$six")" '1:'
check "$(jq 'del(.[3])' <<<"$six")" '1:'
check "$(jq '.[1]."has-focus" = false' <<<"$six")" '1:'
check "$desktops" '0:'
check "$(jq '.[:7]' <<<"$desktops")" '0:'
check "$(jq '.[:7] | .[6]."is-native-fullscreen" = true' <<<"$desktops")" \
    '0:<-m space --create><-m space --focus 7><wallpaper><-m space 2 --focus>'
check "$(jq '.[:4]' <<<"$desktops")" \
    '1:<-m space --create><-m space --focus 5><-m space 2 --focus>' '-m space --focus 5'
printf 'create_spaces snapshot and refill checks passed\n'
