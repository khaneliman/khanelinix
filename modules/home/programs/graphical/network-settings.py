"""Live settings for connections managed by systemd-networkd."""

import html
import ipaddress
import json
import subprocess
import sys


def run(*argv):
    return subprocess.check_output(argv, text=True, stderr=subprocess.PIPE)


def dialog(kind, *options, title="Network settings", buttons=(), content=""):
    result = subprocess.run(
        [
            "zenity",
            f"--{kind}",
            f"--title={title}",
            *options,
            *(f"--extra-button={label}" for label in buttons),
        ],
        input=content,
        stdout=subprocess.PIPE,
        text=True,
        check=False,
    )
    # Extra buttons print their label but exit with the same code as Cancel.
    return result.returncode == 0, result.stdout.strip()


def confirm(label, text):
    accepted, _ = dialog(
        "question",
        "--no-markup",
        "--default-cancel",
        "--cancel-label=Cancel",
        f"--ok-label={label}",
        f"--text={text}",
    )
    return accepted


def actions(link):
    managed = link.get("AdministrativeState") in ("configured", "configuring")
    if not managed or not link.get("NetworkFile"):
        return []
    choices = []
    if "--resolved" in sys.argv:
        choices.append("Edit DNS")
    # Carrier is independent of whether the interface is enabled.
    up = "up" in (link.get("FlagsString") or "").split(",")
    if up and "DHCPv4Client" in link and link["OperationalState"] != "no-carrier":
        choices.append("Renew DHCP")
    if link.get("ActivationPolicy") in ("up", "down", "manual"):
        choices.append("Disconnect" if up else "Connect")
    return choices


def state(link):
    names = {"routable": "Connected", "no-carrier": "No carrier", "off": "Off"}
    return names.get(link["OperationalState"], link["OperationalState"])


def choose(links):
    rows = []
    for link in sorted(
        links, key=lambda item: (item["OperationalState"] != "routable", item["Index"])
    ):
        addresses = (
            a["AddressString"] for a in link.get("Addresses", []) if a["Scope"] == 0
        )
        access = "Manage" if actions(link) else "View only"
        rows.extend(
            [
                str(link["Index"]),
                link["Name"],
                state(link),
                next(addresses, "-"),
                access,
            ]
        )
    return dialog(
        "list",
        "--width=680",
        "--height=300",
        "--text=Choose an interface to view or change its settings.",
        "--column=Index",
        "--hide-column=1",
        "--column=Interface",
        "--column=State",
        "--column=Address",
        "--column=Access",
        "--cancel-label=Close",
        "--ok-label=Open",
        buttons=["Refresh"],
        content="\n".join(rows) + "\n",
    )


def dns_endpoint(server):
    address = server["AddressString"]
    if port := server.get("Port"):
        address = f"[{address}]:{port}" if ":" in address else f"{address}:{port}"
    if name := server.get("ServerName"):
        address += f"#{name}"
    return address


def details(link, choices, notice):
    lines = [f"Interface    {link['Name']}", f"State        {state(link)}", ""]
    for addr in link.get("Addresses", []):
        lines.append(f"Address      {addr['AddressString']}/{addr['PrefixLength']}")
    for route in link.get("Routes", []):
        if route.get("DestinationPrefixLength") == 0 and route.get("GatewayString"):
            lines.append(f"Gateway      {route['GatewayString']}")
    for server in link.get("DNS", []):
        source = " (custom)" if server.get("ConfigSource") == "runtime" else ""
        lines.append(f"DNS          {dns_endpoint(server)}{source}")
    lines.append("")
    lines.append(
        "Changes are temporary. NixOS settings stay the same."
        if choices
        else "View only."
    )
    if notice:
        lines.append(notice)
    return dialog(
        "text-info",
        "--font=Monospace 11",
        "--width=720",
        "--height=380",
        "--ok-label=Back",
        "--cancel-label=Close",
        title="Connection details",
        buttons=choices,
        content="\n  " + "\n  ".join(lines),
    )


def edit_dns(link):
    name, index = link["Name"], str(link["Index"])
    servers = link.get("DNS", [])
    current = [dns_endpoint(s) for s in servers]
    override = any(s.get("ConfigSource") == "runtime" for s in servers)
    value = " ".join(current)
    while True:
        apply, value = dialog(
            "entry",
            "--width=580",
            "--ok-label=Apply",
            f"--text=DNS servers for {html.escape(name)}\n"
            "Separate IPv4 or IPv6 addresses with spaces.\n"
            "System-wide and VPN DNS rules still apply.",
            f"--entry-text={value}",
            buttons=["Reset DNS"] if override else [],
        )
        if not apply:
            if not override or value != "Reset DNS":
                return None
            if confirm(
                "Reset DNS",
                f"Reset DNS on {name}?\nThis clears all temporary DNS settings "
                "on this interface, including search domains.",
            ):
                return ["resolvectl", "revert", index]
            return None
        try:
            # Retain existing ports and TLS names when editing other servers.
            addresses = [
                a if a in current else str(ipaddress.ip_address(a))
                for a in value.replace(",", " ").split()
            ]
        except ValueError:
            addresses = []
        if not addresses:
            dialog("error", "--text=Enter at least one valid IPv4 or IPv6 address.")
        elif addresses == current:
            return None
        else:
            return ["resolvectl", "dns", index, *addresses]


def command(link, action):
    if action == "Edit DNS":
        return edit_dns(link)
    if action == "Disconnect" and not confirm(
        action,
        f"Disconnect {link['Name']}?\nThis can end remote sessions and interrupt transfers.",
    ):
        return None
    verb = {"Connect": "up", "Disconnect": "down", "Renew DHCP": "renew"}[action]
    return ["networkctl", verb, str(link["Index"])]


def refresh(link, action=None):
    current = json.loads(
        run("networkctl", "--json=short", "status", str(link["Index"]))
    )
    # A device can disappear or be reassigned while a dialog is open.
    keys = ["Index", "Name", "HardwareAddress", "NetworkFile"]
    if action == "Edit DNS":
        keys.append("DNS")
    changed = any(current.get(key) != link.get(key) for key in keys)
    if changed or (action and action not in actions(current)):
        raise ValueError("This connection changed. Select it again.")
    return current


def manage(link):
    notice = ""
    while True:
        choices = actions(link)
        back, action = details(link, choices, notice)
        if back:
            return
        if action not in choices:
            sys.exit(0)
        argv = command(link, action)
        if not argv:
            continue
        refresh(link, action)
        run(*argv)
        link = refresh(link)
        notice = "DHCP renewal requested." if action == "Renew DHCP" else ""


def main():
    while True:
        try:
            snapshot = run("networkctl", "--json=short", "list")
        except subprocess.CalledProcessError:
            # Standalone homes may have neither NetworkManager nor networkd.
            refresh_list, _ = dialog(
                "text-info",
                "--font=Monospace 11",
                "--width=600",
                "--height=300",
                "--ok-label=Refresh",
                "--cancel-label=Close",
                content="View only. Could not read networkd settings.\n\n"
                + run("ip", "-brief", "address", "show"),
            )
            if refresh_list:
                continue
            return

        links = {
            str(link["Index"]): link
            for link in json.loads(snapshot)["Interfaces"]
            if link["Type"] != "loopback"
        }
        if not links:
            dialog("info", "--text=No network interfaces found.")
            return
        selected, index = choose(links.values())
        if not selected:
            if index == "Refresh":
                continue
            return
        if index not in links:
            continue
        try:
            manage(links[index])
        except (ValueError, subprocess.CalledProcessError) as error:
            message = (
                error.stderr.strip()
                if isinstance(error, subprocess.CalledProcessError)
                else str(error)
            )
            if "InteractiveAuthenticationRequired" in message:
                message = "Administrator approval is required. Check that your desktop authentication agent is running."
            dialog(
                "error",
                "--no-markup",
                f"--text={message or 'Could not change this connection.'}",
            )


if __name__ == "__main__":
    main()
