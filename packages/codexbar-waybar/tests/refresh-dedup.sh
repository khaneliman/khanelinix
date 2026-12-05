#!/usr/bin/env bash
set -euo pipefail

wrapper="$1"
wrapper_shell="$2"

test_root="$(mktemp -d)"
trap 'rm -rf "$test_root"' EXIT

mkdir -p "$test_root/home" "$test_root/cache" "$test_root/config/codexbar-waybar"
log_file="$test_root/invocations.log"
: >"$log_file"

fake_codexbar="$test_root/fake-codexbar"
cat >"$fake_codexbar" <<SH
#!$wrapper_shell
set -euo pipefail
provider=""
while [[ \$# -gt 0 ]]; do
    case "\$1" in
        --provider)
            provider="\${2:-}"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done
printf '%s\n' "\$provider" >>"\${CODEXBAR_LOG}"
sleep 0.2
case "\$provider" in
    codex)
        printf '%s\n' '[{"provider":"codex","source":"codex-cli","usage":{"primary":{"usedPercent":15,"resetsAt":"2099-10-05T04:18:34Z"},"secondary":{"usedPercent":40},"codexResetCredits":{"availableCount":1,"credits":[{"status":"available","expires_at":"2099-10-05T04:18:34Z"}]}}}]'
        ;;
    antigravity)
        printf '%s\n' '[{"provider":"antigravity","source":"offline","usage":{"loginMethod":"offline"}}]'
        ;;
    *)
        printf '[]\n'
        ;;
esac
SH
chmod +x "$fake_codexbar"

run_wrapper() {
    local providers="$1"
    local force="${2:-0}"

    HOME="$test_root/home" \
        XDG_CACHE_HOME="$test_root/cache" \
        XDG_CONFIG_HOME="$test_root/config" \
        CODEXBAR_BIN="$fake_codexbar" \
        CODEXBAR_LOG="$log_file" \
        CODEXBAR_PROVIDERS="$providers" \
        CODEXBAR_STAGGER=0 \
        CODEXBAR_PROVIDER_TIMEOUT=0 \
        CODEXBAR_RESET_INVENTORY=0 \
        CODEXBAR_MIN_REFRESH_SECS=240 \
        CODEXBAR_FORCE_REFRESH="$force" \
        "$wrapper_shell" "$wrapper"
}

# 1. Two concurrent runs with MIN_REFRESH_SECS=240 serialize via flock and only
# execute one fetch cycle total (2 provider calls: codex + antigravity).
run_wrapper "codex antigravity" >"$test_root/out1.json" &
pid1=$!
run_wrapper "codex antigravity" >"$test_root/out2.json" &
pid2=$!
wait "$pid1" "$pid2"

[[ "$(wc -l <"$log_file")" -eq 2 ]]
jq -e '.percentage == 40 and .text == "🤖 40%" and (.tooltip | contains("quota unavailable"))' "$test_root/out1.json" >/dev/null
jq -e '.percentage == 40 and .text == "🤖 40%" and (.tooltip | contains("quota unavailable"))' "$test_root/out2.json" >/dev/null

# 2. A follow-up run within the refresh window skips codexbar even when one
# provider errored/offline, and re-renders updated state.json preferences.
printf '{"barProvider":"codex","resetTimeFormat":"utc"}\n' >"$test_root/config/codexbar-waybar/state.json"
out3="$(run_wrapper "codex antigravity")"
[[ "$(wc -l <"$log_file")" -eq 2 ]]
jq -e '
    .percentage == 40
    and .text == "🤖 15% • 40%"
    and (.tooltip | contains("quota unavailable"))
    and (.tooltip | contains("4:18 AM UTC"))
' <<<"$out3" >/dev/null

# 3. Changing CODEXBAR_PROVIDERS invalidates the refresh window and fetches.
out4="$(run_wrapper "codex")"
[[ "$(wc -l <"$log_file")" -eq 3 ]]
jq -e '
    .percentage == 40
    and .text == "🤖 15% • 40%"
    and (.tooltip | contains("quota unavailable") | not)
' <<<"$out4" >/dev/null

# 4. CODEXBAR_FORCE_REFRESH=1 bypasses the refresh window.
out5="$(run_wrapper "codex" 1)"
[[ "$(wc -l <"$log_file")" -eq 4 ]]
jq -e '.percentage == 40 and .text == "🤖 15% • 40%"' <<<"$out5" >/dev/null

# 5. Backdating fetchedAt past MIN_REFRESH_SECS triggers a fresh fetch.
refresh_meta="$test_root/cache/codexbar-waybar/last-refresh.json"
jq -c '.fetchedAt -= 300' "$refresh_meta" >"$refresh_meta.tmp"
mv -f "$refresh_meta.tmp" "$refresh_meta"
out6="$(run_wrapper "codex")"
[[ "$(wc -l <"$log_file")" -eq 5 ]]
jq -e '.percentage == 40 and .text == "🤖 15% • 40%"' <<<"$out6" >/dev/null
