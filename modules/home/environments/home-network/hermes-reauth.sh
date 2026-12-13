# Runs as root on the home server, after the caller sets provider to codex or
# google. Signs Hermes into that provider again, drops the logins the new one
# replaces, and checks that Hermes answers through it.
set -eu
: "${provider:?the hermes-reauth wrapper sets provider}"

container=HermesAgent

# Hermes owns its state as uid 99, so every command runs as that user.
as_gateway() {
    docker exec -u 99:100 -e HERMES_HOME=/opt/data -e HOME=/opt/data "$@"
}

pool_python() {
    as_gateway -i -w /opt/hermes "$@" "$container" /opt/hermes/.venv/bin/python3 -
}

codex_login() {
    old_ids=$(
        pool_python <<'PY'
from agent.credential_pool import load_pool

print(" ".join(entry.id for entry in load_pool("openai-codex").entries()))
PY
    )

    echo "Approve the code from a private browser window so the sign-in is new."
    as_gateway -it "$container" hermes auth add openai-codex --type oauth --priority 0 --no-browser

    # `hermes auth remove` would also suppress the new login's source, so remove
    # pool rows directly. Every row that predates this login goes: the pool
    # holds one account, and a new login of an account revokes its older ones.
    # Match rows by account first if a second account is ever pooled.
    pool_python -e OLD_IDS="$old_ids" <<'PY'
import os

from agent.credential_pool import load_pool

for old_id in os.environ["OLD_IDS"].split():
    pool = load_pool("openai-codex")
    index, matched, _error = pool.resolve_target(old_id)
    if matched is not None:
        pool.remove_index(index)
        print(f"Removed old login {old_id}")
PY
}

# The Google plugin keys logins by account and replaces a repeat sign-in in
# place, so there is nothing to clean up. It waits on a loopback callback that a
# browser on another machine cannot reach; the user pastes the redirect URL.
google_login() {
    echo "Sign in with the Google AI Ultra account in any browser. It then shows a"
    echo "refused-connection page; copy that page's full URL and paste it below."
    as_gateway -it "$container" hermes auth add google-ai-ultra --no-browser
}

case "$provider" in
codex)
    codex_login
    test_chat="hermes chat"
    ;;
google)
    google_login
    test_chat="hermes chat --provider google-ai-ultra -m gemini-4-neon"
    ;;
esac

docker restart "$container" >/dev/null
tries=0
until [ "$(docker inspect -f '{{.State.Health.Status}}' "$container")" = healthy ]; do
    tries=$((tries + 1))
    if [ "$tries" -gt 30 ]; then
        echo "$container did not become healthy after the restart." >&2
        exit 1
    fi
    sleep 2
done

# shellcheck disable=SC2086 # test_chat is a word list of fixed arguments.
if as_gateway "$container" $test_chat -q 'Reply with exactly: auth ok' --oneshot -Q | grep -qi '^auth ok'; then
    echo "Hermes answered through the new login."
else
    echo "The new login is saved, but the test chat did not answer." >&2
    exit 1
fi
