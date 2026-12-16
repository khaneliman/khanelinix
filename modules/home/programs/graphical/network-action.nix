{
  lib,
  osConfig,
  pkgs,
}:
let
  inherit (lib) getExe getExe';
  jq = getExe pkgs.jq;
  status = pkgs.writeShellScript "network-status" ''
    set -euo pipefail
    networkctl=${getExe' pkgs.systemd "networkctl"}
    zenity=${getExe pkgs.zenity}

    while true; do
      if ! snapshot=$("$networkctl" --json=short list); then
        # Standalone homes may have neither NetworkManager nor networkd.
        links=$(${getExe' pkgs.iproute2 "ip"} -brief address show)
        "$zenity" --text-info --title="Network status" --font="Monospace 11" \
          --width=600 --height=300 --ok-label=Refresh --cancel-label=Close <<< "$links" || exit 0
        continue
      fi

      links=$(${jq} -r '
        .Interfaces | map(select(.Type != "loopback"))
        | sort_by(.OperationalState != "routable", .Index)[]
        | .Index, .Name,
          ({"routable": "Connected", "no-carrier": "No carrier"}[.OperationalState] // .OperationalState),
          (first(.Addresses[]? | select(.Scope == 0) | .AddressString) // "-")
      ' <<< "$snapshot")
      if [[ -z $links ]]; then
        exec "$zenity" --info --title="Network status" --text="No network interfaces found."
      fi

      if ! index=$("$zenity" --list --title="Network status" --width=580 --height=300 \
        --text="Select a connection to view its addresses, gateway and DNS." \
        --column=Index --hide-column=1 --column=Interface --column=State --column=Address \
        --cancel-label=Close --ok-label=Details --extra-button=Refresh <<< "$links"); then
        [[ $index == Refresh ]] && continue
        exit 0
      fi
      [[ $index =~ ^[0-9]+$ ]] || exit 0
      details=$(${jq} -r --argjson index "$index" '
        .Interfaces[] | select(.Index == $index)
        | "Interface    \(.Name)",
          "State        \(.OperationalState) (\(.AdministrativeState))",
          "",
          (.Addresses[]? | "Address      \(.AddressString)/\(.PrefixLength)"),
          (.Routes[]? | select(.DestinationPrefixLength == 0 and .GatewayString) | "Gateway      \(.GatewayString)"),
          (.DNS[]? | "DNS          \(.AddressString)")
      ' <<< "$snapshot")
      "$zenity" --text-info --title="Connection details" --font="Monospace 11" \
        --width=600 --height=340 --ok-label=Back --cancel-label=Close <<< "$details" || exit 0
    done
  '';
in
if osConfig.networking.networkmanager.enable or false then
  {
    label = "Network settings";
    command = getExe' pkgs.networkmanagerapplet "nm-connection-editor";
  }
else
  {
    label = "Network status";
    command = "${status}";
  }
