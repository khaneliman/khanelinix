{ pkgs }:
pkgs.writeShellApplication {
  name = "confirm-notification";
  runtimeInputs = with pkgs; [
    coreutils
    libnotify
    systemd
  ];
  text = ''
    seconds=$1 title=$2 body=$3 accept=$4 cancel=$5
    # A visible control center can keep notifications past their expiry.
    # Flush the ID so a timed-out prompt can be withdrawn from the feed.
    status=0
    reply=$(timeout "$seconds" stdbuf -oL notify-send --print-id --wait \
      --action="cancel=$cancel" --action="accept=$accept" \
      --expire-time="$((seconds * 1000))" -- "$title" "$body") || status=$?
    if [[ $status == 124 && $reply =~ ^[0-9]+$ ]]; then
      busctl --user --timeout=1s call org.freedesktop.Notifications \
        /org/freedesktop/Notifications org.freedesktop.Notifications CloseNotification u "$reply"
    fi
    accepted=$'^[0-9]+\naccept$'
    [[ $status == 0 && $reply =~ $accepted ]]
  '';
}
