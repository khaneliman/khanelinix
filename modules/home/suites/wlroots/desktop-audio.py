"""Choose the devices used by applications that follow the system defaults."""

import json
import os
import subprocess
import sys

FILTERS = {
    "effect_output.rnnoise": "Noise suppression",
    "effect_output.echo-cancel": "Echo cancellation",
}


def pactl(*args):
    return subprocess.check_output(["pactl", *args], text=True, stderr=subprocess.PIPE)


def devices(kind):
    items = json.loads(pactl("-f", "json", "list", kind + "s"))
    return [d for d in items if d["properties"].get("device.class") != "monitor"]


def description(device):
    name = device["name"]
    return FILTERS.get(name, device["description"] or name)


def mic_route(name=None, sources=None):
    if sources is None:
        name = pactl("get-default-source").strip()
        sources = devices("source")
    sources = {d["index"]: d for d in sources}
    mic = next((d for d in sources.values() if d["name"] == name), None)
    if mic is None:
        return []

    route = [mic]
    if name in FILTERS:
        # A filter can report unmuted while its actual microphone is muted.
        inputs = {
            stream["properties"].get("node.name"): stream["source"]
            for stream in devices("source-output")
        }
        while name in FILTERS:
            source = sources.get(
                inputs.get(name.replace("effect_output.", "effect_input."))
            )
            if not source or source in route:
                break
            route.append(source)
            name = source["name"]
    return route


def muted(route):
    return any(d["mute"] for d in route)


def set_mute(route, mute):
    if not route:
        raise ValueError("No default microphone available.")
    mic = route[0]
    blocked = [d for d in route[1:] if d["mute"]]
    if not mute and blocked:
        names = ", ".join(map(description, blocked))
        response = subprocess.run(
            [
                "zenity",
                "--question",
                "--width=440",
                "--title=Audio devices",
                "--no-markup",
                "--default-cancel",
                f"--text=Unmute {names} too?\nOther apps using these inputs will also hear them.",
                "--ok-label=Unmute inputs",
                "--cancel-label=Keep muted",
            ],
            check=False,
        )

        # Do not unmute a replacement device or undo a newer mute decision.
        def state(devices):
            return [(d["index"], d["name"], d["mute"]) for d in devices]

        if response.returncode or state(mic_route()) != state(route):
            return
        for device in blocked:
            pactl("set-source-mute", device["name"], "0")
    pactl("set-source-mute", mic["name"], "1" if mute else "0")


def choose():
    defaults = json.loads(pactl("-f", "json", "info"))
    rows = []
    choices = {}
    sources = devices("source")
    route = mic_route(defaults.get("default_source_name"), sources)
    for kind, label, items in (
        ("sink", "Output", devices("sink")),
        ("source", "Input", sources),
    ):
        for device in items:
            name = device["name"]
            current = name == defaults.get(f"default_{kind}_name")
            state = "Default" if current else "Available"
            if device["mute"] or (current and kind == "source" and muted(route)):
                state = "Default, muted" if current else "Muted"
            key = str(len(choices))
            choices[key] = kind, name
            rows.extend(
                (key, label, " ".join(description(device).split()) or name, state)
            )

    dialog = [
        "zenity",
        "--list",
        "--title=Audio devices",
        "--width=620",
        "--height=360",
        "--text=Select a device to make it the default.",
        "--column=ID",
        "--hide-column=1",
        "--print-column=1",
        "--column=Route",
        "--column=Device",
        "--column=Status",
        "--ok-label=Use device",
        "--cancel-label=Done",
        "--extra-button=Mixer",
    ]
    if route:
        mute = "Unmute mic" if muted(route) else "Mute mic"
        dialog.append(f"--extra-button={mute}")
    # Zenity extra buttons print their label and return the same status as Cancel.
    result = subprocess.run(
        [*dialog, "--", *rows],
        stdout=subprocess.PIPE,
        text=True,
        check=False,
    )
    choice = result.stdout.strip()
    if choice == "Mixer":
        os.execlp("pwvucontrol", "pwvucontrol")
    if route and choice == mute:
        current = mic_route()
        if current and current[0]["index"] == route[0]["index"]:
            set_mute(current, not muted(route))
    elif result.returncode == 0 and choice in choices:
        kind, name = choices[choice]
        # A mute key may have been pressed while the dialog was open.
        if kind == "source" and muted(mic_route()):
            pactl("set-source-mute", name, "1")
        pactl(f"set-default-{kind}", name)
    else:
        return False
    return True


try:
    if sys.argv[1:] in (["mic-status"], ["mic"]):
        if sys.argv[1] == "mic":
            route = mic_route()
            state = os.environ.get("SWAYNC_TOGGLE_STATE")
            set_mute(route, {"true": True, "false": False}.get(state, not muted(route)))
        print(str(muted(mic_route())).lower())
    else:
        while choose():
            pass
except (OSError, ValueError, subprocess.CalledProcessError) as error:
    message = getattr(error, "stderr", None) or str(error)
    if sys.argv[1:] == ["mic-status"]:
        sys.exit(message)
    subprocess.run(
        [
            "zenity",
            "--error",
            "--title=Audio devices",
            "--no-markup",
            f"--text={message}",
        ],
        check=False,
    )
    sys.exit(1)
