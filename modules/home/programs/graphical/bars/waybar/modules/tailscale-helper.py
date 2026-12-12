"""Waybar custom/tailscale helper for status tooltips, toggling, and copying IPv4."""

import html
import ipaddress
import json
import os
import subprocess
import sys

ICON_CONNECTED = "󰦝"
ICON_DISCONNECTED = "󰦞"
ICON_WARNING = "󰻌"
MAX_TOOLTIP_PEERS = 6


def theme_colors():
    """Return theme colors from environment with Tokyo Night-compatible fallbacks."""
    return {
        "accent": os.environ.get("WAYBAR_THEME_ACCENT", "#7aa2f7"),
        "secondary": os.environ.get("WAYBAR_THEME_SECONDARY", "#7dcfff"),
        "success": os.environ.get("WAYBAR_THEME_SUCCESS", "#9ece6a"),
        "warning": os.environ.get("WAYBAR_THEME_WARNING", "#e0af68"),
        "danger": os.environ.get("WAYBAR_THEME_DANGER", "#f7768e"),
        "muted": os.environ.get("WAYBAR_THEME_MUTED", "#565f89"),
    }


def read_status(run=subprocess.run):
    """Run `tailscale status --json` and return `(data, error_message)`."""
    try:
        result = run(
            ["tailscale", "status", "--json"],
            capture_output=True,
            text=True,
            check=False,
            timeout=5,
        )
    except FileNotFoundError:
        return None, "tailscale CLI not found"
    except subprocess.TimeoutExpired:
        return None, "tailscale status timed out"
    except OSError as error:
        return None, str(error)

    stdout = (result.stdout or "").strip()
    stderr = (result.stderr or "").strip()

    if stdout:
        try:
            parsed = json.loads(stdout)
        except json.JSONDecodeError as error:
            if result.returncode != 0 and stderr:
                return None, stderr
            return None, f"Invalid JSON from tailscale: {error}"
        if isinstance(parsed, dict):
            return parsed, None
        return None, "Unexpected JSON payload from tailscale"

    if result.returncode != 0:
        return None, stderr or f"tailscale exited {result.returncode}"

    return None, "Empty response from tailscale"


def classify_state(data, error):
    """Map Tailscale status JSON to `(icon, css_class, label, color)`."""
    palette = theme_colors()

    if error or not isinstance(data, dict):
        return ICON_DISCONNECTED, "disconnected", "Unavailable", palette["danger"]

    backend = data.get("BackendState") or ""
    self_info = data.get("Self")
    if not isinstance(self_info, dict):
        self_info = {}

    if backend == "Running":
        if self_info.get("Online") is True:
            return ICON_CONNECTED, "connected", "Connected", palette["secondary"]
        return ICON_WARNING, "warning", "Offline", palette["warning"]

    if backend == "Starting":
        return ICON_WARNING, "warning", "Starting", palette["warning"]
    if backend == "NeedsLogin":
        return ICON_WARNING, "warning", "Needs Login", palette["warning"]
    if backend == "NeedsMachineAuth":
        return ICON_WARNING, "warning", "Needs Auth", palette["warning"]
    if backend in ("Stopped", "NoState"):
        return ICON_DISCONNECTED, "disconnected", "Stopped", palette["danger"]

    return ICON_WARNING, "warning", str(backend) or "Unknown", palette["warning"]


def primary_ipv4(self_info):
    """Return the first IPv4 address in `TailscaleIPs`, or fallback entry."""
    if not isinstance(self_info, dict):
        return None
    ips = self_info.get("TailscaleIPs")
    if not isinstance(ips, list):
        return None

    first = None
    for raw in ips:
        if not isinstance(raw, str) or not raw:
            continue
        candidate = raw.split("/", 1)[0].strip()
        if first is None and candidate:
            first = candidate
        try:
            if isinstance(ipaddress.ip_address(candidate), ipaddress.IPv4Address):
                return candidate
        except ValueError:
            continue
    return first


def trim_dns_name(dns_name):
    """Strip trailing root dot from a MagicDNS FQDN."""
    if not isinstance(dns_name, str):
        return ""
    return dns_name.rstrip(".")


def short_peer_name(peer):
    """Return short MagicDNS hostname or HostName for a peer object."""
    if not isinstance(peer, dict):
        return "unknown"
    dns = trim_dns_name(peer.get("DNSName"))
    if dns:
        return dns.split(".", 1)[0]
    hostname = peer.get("HostName")
    if isinstance(hostname, str) and hostname:
        return hostname
    return "unknown"


def active_exit_node(data):
    """Return active exit node label if one is configured, else `None`."""
    if not isinstance(data, dict):
        return None
    status = data.get("ExitNodeStatus")
    if not isinstance(status, dict):
        return None

    target_id = status.get("ID")
    peers = data.get("Peer")
    if isinstance(target_id, str) and target_id and isinstance(peers, dict):
        for peer in peers.values():
            if isinstance(peer, dict) and peer.get("ID") == target_id:
                return short_peer_name(peer)

    ips = status.get("TailscaleIPs")
    if isinstance(ips, list) and ips and isinstance(ips[0], str):
        return ips[0].split("/", 1)[0]

    return target_id if isinstance(target_id, str) and target_id else None


def build_payload(data, error):
    """Build Waybar custom JSON payload with HTML-escaped Pango tooltip."""
    palette = theme_colors()
    icon, css_class, label, color = classify_state(data, error)

    lines = [
        f"<b>Tailscale</b>  <span color='{html.escape(color, quote=True)}'>{html.escape(label)}</span>"
    ]

    if error:
        lines.append(
            f"<span color='{html.escape(palette['danger'], quote=True)}'>{html.escape(error)}</span>"
        )

    if isinstance(data, dict):
        tailnet = data.get("CurrentTailnet")
        tailnet_name = tailnet.get("Name") if isinstance(tailnet, dict) else None
        self_info = data.get("Self") if isinstance(data.get("Self"), dict) else {}
        ipv4 = primary_ipv4(self_info)
        dns_name = trim_dns_name(self_info.get("DNSName"))
        exit_node = active_exit_node(data)

        detail_rows = []
        if isinstance(tailnet_name, str) and tailnet_name:
            detail_rows.append(("Tailnet", tailnet_name))
        if ipv4:
            detail_rows.append(("IP", ipv4))
        if dns_name:
            detail_rows.append(("MagicDNS", dns_name))
        if exit_node:
            detail_rows.append(("Exit Node", exit_node))

        if detail_rows:
            lines.append("")
            muted = html.escape(palette["muted"], quote=True)
            for key, value in detail_rows:
                lines.append(
                    f"<span color='{muted}'>{html.escape(key)}:</span> {html.escape(str(value))}"
                )

        peer_map = data.get("Peer")
        if isinstance(peer_map, dict):
            peers = [p for p in peer_map.values() if isinstance(p, dict)]
            online_count = sum(1 for p in peers if p.get("Online") is True)
            lines.append("")
            lines.append(
                f"<span color='{html.escape(palette['accent'], quote=True)}'><b>Peers ({online_count}/{len(peers)} online)</b></span>"
            )
            sorted_peers = sorted(
                peers,
                key=lambda p: (p.get("Online") is not True, short_peer_name(p).lower()),
            )
            for peer in sorted_peers[:MAX_TOOLTIP_PEERS]:
                is_online = peer.get("Online") is True
                dot_color = palette["success"] if is_online else palette["muted"]
                dot = "●" if is_online else "○"
                name = short_peer_name(peer)
                peer_ip = primary_ipv4(peer)
                ip_suffix = f" ({peer_ip})" if peer_ip else ""
                lines.append(
                    f"  <span color='{html.escape(dot_color, quote=True)}'>{dot}</span> "
                    f"{html.escape(name)}{html.escape(ip_suffix)}"
                )
            omitted = len(sorted_peers) - MAX_TOOLTIP_PEERS
            if omitted > 0:
                lines.append(f"  <small>+ {omitted} more</small>")

        backend = data.get("BackendState") or ""
        health = data.get("Health")
        if isinstance(health, list):
            notices = [
                msg
                for msg in health
                if isinstance(msg, str)
                and msg
                and not (backend == "Stopped" and msg == "Tailscale is stopped.")
            ]
            if notices:
                lines.append("")
                warn_color = html.escape(palette["warning"], quote=True)
                for msg in notices:
                    lines.append(
                        f"<span color='{warn_color}'>{html.escape(msg)}</span>"
                    )

    lines.append("")
    lines.append(
        f"<span color='{html.escape(palette['muted'], quote=True)}'><small>Left-click: toggle  ·  Right-click: copy IP</small></span>"
    )

    return {
        "text": icon,
        "tooltip": "\n".join(lines),
        "class": css_class,
    }


def signal_waybar(run=subprocess.run):
    """Send RTMIN signal to Waybar to force an immediate status refresh."""
    sig = os.environ.get("WAYBAR_TAILSCALE_SIGNAL", "9")
    for proc_name in (".waybar-wrapped", "waybar"):
        try:
            res = run(
                ["pkill", f"-RTMIN+{sig}", "-x", proc_name],
                check=False,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=3,
            )
            if getattr(res, "returncode", 1) == 0:
                return
        except (OSError, subprocess.SubprocessError):
            continue


def toggle(run=subprocess.run):
    """Toggle Tailscale up or down, then signal Waybar."""
    data, _ = read_status(run)
    backend = data.get("BackendState") if isinstance(data, dict) else ""
    subcommand = "down" if backend == "Running" else "up"
    try:
        result = run(
            ["tailscale", subcommand],
            capture_output=True,
            text=True,
            check=False,
            timeout=15,
        )
        returncode = getattr(result, "returncode", 0)
    except (OSError, subprocess.SubprocessError):
        returncode = 1
    signal_waybar(run)
    return returncode


def copy_ip(run=subprocess.run):
    """Copy primary Tailscale IPv4 address with wl-copy and notify-send."""
    data, _ = read_status(run)
    ip = primary_ipv4(data.get("Self") if isinstance(data, dict) else None)
    if ip:
        try:
            run(["wl-copy"], input=ip, text=True, check=False, timeout=3)
            run(
                [
                    "notify-send",
                    "-a",
                    "Tailscale",
                    "-t",
                    "3000",
                    "Tailscale IP copied",
                    ip,
                ],
                check=False,
                timeout=3,
            )
        except (OSError, subprocess.SubprocessError):
            return 1
        return 0

    try:
        run(
            [
                "notify-send",
                "-a",
                "Tailscale",
                "-t",
                "3000",
                "Tailscale IP unavailable",
                "No Tailscale IPv4 address",
            ],
            check=False,
            timeout=3,
        )
    except (OSError, subprocess.SubprocessError):
        return 1
    return 0


def main(argv=None):
    args = sys.argv[1:] if argv is None else list(argv)
    action = args[0] if args else "status"

    if action == "toggle":
        return toggle()
    if action == "copy-ip":
        return copy_ip()

    data, error = read_status()
    print(json.dumps(build_payload(data, error), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
