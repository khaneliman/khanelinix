"""Waybar capture indicators from PipeWire links and direct video device opens."""

import html
import json
import os
import select
import subprocess
import sys
from pathlib import Path

ICON_MIC = "󰍬"
ICON_AUDIO_UNKNOWN = "󰍮"
ICON_CAM = "󰕧"
ICON_CAM_UNCONFIRMED = "󰯜"
ICON_SCREEN = "󱒃"

LABELS = {
    "Mic": ("Microphone", ICON_MIC, "danger"),
    "Cam": ("Camera", ICON_CAM, "danger"),
    "Screen": ("Screen sharing or capture", ICON_SCREEN, "danger"),
    "Audio?": ("Audio capture (unknown source)", ICON_AUDIO_UNKNOWN, "warning"),
    "Video?": ("Video capture (unknown source)", ICON_CAM_UNCONFIRMED, "warning"),
    "Cam?": (
        "Video device open (capture unconfirmed)",
        ICON_CAM_UNCONFIRMED,
        "warning",
    ),
}


def theme_colors():
    """Return theme colors from environment with Tokyo Night-compatible fallbacks."""
    return {
        "danger": os.environ.get("WAYBAR_THEME_DANGER", "#f7768e"),
        "warning": os.environ.get("WAYBAR_THEME_WARNING", "#e0af68"),
    }


SCREEN_NODES = (
    "xdpw_",
    "wayland-share",
    "xdg-desktop-portal-wlr",
    "xdg-desktop-portal-hyprland",
)


def capture_kind(stream, source, port):
    name = str(source.get("node.name", "")).lower()
    if stream.get("media.class") == "Stream/Input/Audio":
        source_class = str(source.get("media.class", ""))
        if (
            stream.get("stream.monitor")
            or stream.get("stream.capture.sink")
            or stream.get("media.category") == "Monitor"
            or source_class.startswith("Audio/Sink")
            or name.endswith(".monitor")
            # PipeWire can also mark the capture ports of virtual mics as monitors.
            or (
                port.get("port.monitor") and not source_class.startswith("Audio/Source")
            )
        ):
            return None
        if name in ("effect_output.rnnoise", "effect_output.echo-cancel"):
            return "Mic"
        if source_class == "Audio/Source" and not source.get("node.virtual"):
            return "Mic"
        return "Audio?"

    if stream.get("media.class") != "Stream/Input/Video":
        return None
    # Both cameras and desktop portals feed video streams. Prefer source evidence
    # over the role requested by the application.
    if (
        source.get("device.api") in ("v4l2", "libcamera")
        or source.get("api.v4l2.path")
        or source.get("api.libcamera.path")
        or name.startswith(("v4l2_input.", "libcamera_input."))
        or source.get("media.role") == "Camera"
    ):
        return "Cam"
    if (
        source.get("media.role") == "Screen"
        or name.startswith(SCREEN_NODES)
        or "screencast" in name.replace("-", "")
    ):
        return "Screen"
    return {"Screen": "Screen", "Camera": "Cam"}.get(stream.get("media.role"), "Video?")


def app_name(stream, client):
    # Node and media names may contain private window titles.
    for props in (stream, client):
        for key in (
            "application.name",
            "pipewire.access.portal.app_id",
            "application.id",
            "application.process.binary",
        ):
            name = props.get(key)
            if isinstance(name, str) and name.strip():
                return name
    return "Unknown app"


def safe_name(name):
    printable = "".join(c if c.isprintable() else " " for c in name[:64])
    return html.escape(printable.strip() or "Unknown app")


def update_graph(graph, changes):
    for obj in changes:
        info = obj.get("info")
        if info is None:
            graph.pop(obj["id"], None)
        else:
            info.pop("params", None)  # Avoid retaining device format tables.
            graph[obj["id"]] = info


def build_payload(graph, direct):
    apps = {label: set() for label in LABELS}
    apps["Cam?"].update(direct)
    for link in graph.values():
        if link.get("state") != "active":
            continue
        consumer = graph.get(link["input-node-id"], {})
        source = graph.get(link["output-node-id"], {})
        if consumer.get("state") != "running" or source.get("state") != "running":
            continue
        stream = consumer.get("props", {})
        port = graph.get(link.get("output-port-id"), {}).get("props", {})
        kind = capture_kind(stream, source.get("props", {}), port)
        if kind:
            client = graph.get(stream.get("client.id"), {}).get("props", {})
            apps[kind].add(app_name(stream, client))

    palette = theme_colors()
    seen_icons = set()
    text, tooltip = [], []
    for label, names in apps.items():
        if names:
            description, icon, tone = LABELS[label]
            key = (icon, tone)
            if key not in seen_icons:
                seen_icons.add(key)
                color = html.escape(palette[tone], quote=True)
                text.append(f"<span color='{color}'>{icon}</span>")
            safe_names = ", ".join(safe_name(n) for n in sorted(names))
            tooltip.append(f"<b>{description}:</b> {safe_names}")
    return {"text": " ".join(text), "tooltip": "\n".join(tooltip)}


def camera_users(watcher, fuser):
    from inotify_simple import flags

    devices = []
    for device in Path("/dev").glob("video[0-9]*"):
        try:
            watcher.add_watch(
                device, flags.OPEN | flags.CLOSE_WRITE | flags.CLOSE_NOWRITE
            )
            devices.append(device)
        except OSError:
            continue  # Unplugged or not accessible to this user.
    if not devices:
        return set()
    try:
        result = subprocess.run(
            [fuser, *devices], check=False, capture_output=True, text=True, timeout=2
        )
    except (OSError, subprocess.TimeoutExpired):
        return set()
    names = set()
    for pid in result.stdout.split():
        if not pid.isdecimal():
            continue
        try:
            name = Path("/proc", pid, "comm").read_text(errors="replace").strip()
        except OSError:
            continue  # Process exited before we could identify it.
        if name not in ("pipewire", "wireplumber"):
            names.add(name)
    return names


def main(fuser):
    from inotify_simple import INotify, flags

    stream = sys.stdin.buffer
    inputs = [stream]
    try:
        watcher = INotify()
        watcher.add_watch("/dev", flags.CREATE | flags.DELETE | flags.ATTRIB)
        inputs.append(watcher)
    except OSError:
        watcher = None  # PipeWire still works if inotify is unavailable.
    direct = camera_users(watcher, fuser) if watcher else set()
    graph = {}
    previous = None
    pending = bytearray()
    while True:
        ready, _, _ = select.select(inputs, [], [])
        if watcher in ready and any(
            not e.name or e.name.startswith("video") for e in watcher.read()
        ):
            direct = camera_users(watcher, fuser)
        if stream in ready:
            chunk = stream.read1(65536)
            if not chunk:
                print(json.dumps(build_payload({}, direct)), flush=True)
                return
            # pw-dump --raw --monitor emits one array of changed objects per line.
            pending.extend(chunk)
            if b"\n" not in chunk:
                continue
            *lines, pending = pending.split(b"\n")
            for line in lines:
                update_graph(graph, json.loads(line))

        payload = build_payload(graph, direct)
        if payload != previous:
            print(json.dumps(payload), flush=True)
            previous = payload


if __name__ == "__main__":
    main(sys.argv[1])
