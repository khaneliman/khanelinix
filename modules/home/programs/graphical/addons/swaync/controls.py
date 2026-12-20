"""On-demand SwayNC choices. Match each selection against current device state."""

import json
import os
import subprocess
import sys
from typing import NamedTuple

BUS = ["busctl", "--timeout=12s"]


class Choice(NamedTuple):
    label: str
    value: str
    command: list[str]
    active: bool = False
    confirm: str = ""
    action: str = ""


def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.PIPE, timeout=15)


def bus_call(*args):
    return json.loads(run(*BUS, "--json=short", "call", *args))["data"][0]


def set_property(service, path, interface, name, signature, value):
    return [*BUS, "set-property", service, path, interface, name, signature, value]


def bluetooth():
    objects = bus_call(
        "org.bluez",
        "/",
        "org.freedesktop.DBus.ObjectManager",
        "GetManagedObjects",
    )
    adapters = {
        path: info["org.bluez.Adapter1"]
        for path, info in objects.items()
        if "org.bluez.Adapter1" in info
    }
    for path, adapter in adapters.items():
        name = "Bluetooth" if len(adapters) == 1 else adapter["Alias"]["data"]
        powered = adapter["Powered"]["data"]
        state = "false" if powered else "true"
        yield Choice(
            f"{name} on" if powered else f"{name} off",
            f"power:{path}:{state}",
            set_property(
                "org.bluez", path, "org.bluez.Adapter1", "Powered", "b", state
            ),
            powered,
            f"Turn off {name} and disconnect its devices?" if powered else "",
            "Turn off" if powered else "Turn on",
        )
        if not powered:
            continue
        for device, info in objects.items():
            props = info.get("org.bluez.Device1")
            if (
                not props
                or props["Adapter"]["data"] != path
                or not props["Paired"]["data"]
            ):
                continue
            connected = props["Connected"]["data"]
            action = "Disconnect" if connected else "Connect"
            yield Choice(
                props["Alias"]["data"],
                f"{action}:{device}",
                [*BUS, "call", "org.bluez", device, "org.bluez.Device1", action],
                connected,
                action=action,
            )


def network():
    wifi = "wifi" in run("nmcli", "-t", "-f", "TYPE", "device").splitlines()
    enabled = wifi and run("nmcli", "radio", "wifi").strip() == "enabled"
    if wifi:
        state = "off" if enabled else "on"
        yield Choice(
            "Wi-Fi on" if enabled else "Wi-Fi off",
            f"wifi:{state}",
            ["nmcli", "radio", "wifi", state],
            enabled,
            "Turn off Wi-Fi and disconnect?" if enabled else "",
            f"Turn {state}",
        )
    # Use UUIDs for changes, not profile names (which may contain colons).
    profiles = run(
        "nmcli", "-t", "-e", "no", "-f", "UUID,TYPE,ACTIVE,NAME", "connection"
    )
    for line in profiles.splitlines():
        uuid, kind, active, name = line.split(":", 3)
        if kind not in ("802-3-ethernet", "vpn", "wireguard") and not (
            enabled and kind == "802-11-wireless"
        ):
            continue
        connected = active == "yes"
        verb = "down" if connected else "up"
        yield Choice(
            name,
            f"{verb}:{uuid}",
            ["nmcli", "--wait", "12", "connection", verb, "uuid", uuid],
            connected,
            f"Disconnect {name}? This can end remote sessions." if connected else "",
            "Disconnect" if connected else "Connect",
        )


def power():
    service = "org.freedesktop.UPower.PowerProfiles"
    path = "/org/freedesktop/UPower/PowerProfiles"
    info = bus_call(
        service, path, "org.freedesktop.DBus.Properties", "GetAll", "s", service
    )
    available = {p["Profile"]["data"] for p in info["Profiles"]["data"]}
    for profile in json.loads(os.environ["POWER_PROFILES"]):
        mode = profile["mode"]
        if mode in available:
            yield Choice(
                profile["label"],
                mode,
                set_property(service, path, service, "ActiveProfile", "s", mode),
                info["ActiveProfile"]["data"] == mode,
            )


def session():
    if lock := os.environ.get("LOCK_COMMAND"):
        yield Choice("Lock", "lock", [lock])
    yield Choice("Suspend", "suspend", ["systemctl", "suspend"])
    yield Choice("Hibernate", "hibernate", ["systemctl", "hibernate"])
    if os.environ.get("CAN_LOG_OUT"):
        yield Choice(
            "Log out",
            "logout",
            ["wayland-session-stop"],
            confirm="Log out of this session?",
        )
    for label, verb in (("Restart", "reboot"), ("Shut down", "poweroff")):
        yield Choice(
            label, verb, ["systemctl", verb], confirm=f"{label} this computer?"
        )


def activate_session(item):
    run("swaync-client", "-cp", "-sw")
    try:
        # The locker may run until the session is unlocked.
        subprocess.run(item.command, capture_output=True, text=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        run("notify-send", "--urgency=critical", "Session", f"{item.label} failed.")
        raise


def menu(group, selection=None):
    options = list(group())
    if selection not in (None, "cancel"):
        for item in options:
            if item.confirm and selection == item.value:
                return [
                    {"label": item.confirm},
                    {"label": "Cancel", "value": "cancel"},
                    {
                        "label": item.action or item.label,
                        "value": "confirm:" + item.value,
                    },
                ]
            if selection == ("confirm:" if item.confirm else "") + item.value:
                if group == session:
                    activate_session(item)
                else:
                    run(*item.command)
                return menu(group)
        raise ValueError("This choice changed. Refresh and try again.")
    if not options:
        empty = {
            bluetooth: "No Bluetooth adapter",
            network: "No saved connections",
            power: "No power profiles available",
        }
        return [{"label": empty[group]}]
    return [
        {
            "label": item.label,
            "value": item.value,
            "active": item.active,
            "action": item.action,
        }
        for item in options
    ]


if __name__ == "__main__":
    groups = {
        "bluetooth": bluetooth,
        "network": network,
        "power": power,
        "session": session,
    }
    try:
        print(json.dumps(menu(groups[sys.argv[1]], *sys.argv[2:])))
    except subprocess.CalledProcessError as error:
        sys.exit(error.stderr.strip() or "Could not change this setting.")
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        sys.exit(str(error))
