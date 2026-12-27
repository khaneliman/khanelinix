{ pkgs }:
pkgs.writeShellApplication {
  name = "claude-quota-warmup";
  runtimeInputs = [ pkgs.jq ];
  text = ''
    stamp=$CACHE_DIRECTORY/reset
    pending() {
      [[ $1 =~ ^[1-9][0-9]{0,9}$ ]] && (( $1 > EPOCHSECONDS && $1 <= EPOCHSECONDS + 7 * 86400 ))
    }

    if [[ -s $stamp ]] && pending "$(<"$stamp")"; then
      exit 0
    fi

    status=0
    events=$("$@" --output-format stream-json --verbose) || status=$?
    if (( status == 0 )); then
      exit 0
    fi

    # The text error omits the year and rounds the reset time.
    if (( status == 1 )) && reset=$(jq -se '
      last(.[] | select(.type == "rate_limit_event").rate_limit_info)
      | select(.status == "rejected").resetsAt | numbers
    ' <<< "$events") && pending "$reset"; then
      printf '%s\n' "$reset" > "$stamp"
      printf 'Claude quota exhausted; skipping warmups until %(%F %T %Z)T.\n' "$reset"
      exit 0
    fi

    # Keep the failure visible without dumping the verbose session stream.
    jq -Rr 'fromjson? | select(.type == "result") | .result // .errors[]?' <<< "$events" >&2
    exit "$status"
  '';
}
