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
    return json.loads(pactl("-f", "json", "list", kind + "s"))


def choose():
    defaults = json.loads(pactl("-f", "json", "info"))
    rows = []
    choices = {}
    mic = None
    for kind, label in (("sink", "Output"), ("source", "Input")):
        for device in devices(kind):
            name = device["name"]
            if device["properties"].get("device.class") == "monitor":
                continue
            current = name == defaults.get(f"default_{kind}_name")
            if current and kind == "source":
                mic = device
            state = "Default" if current else "Available"
            if device["mute"]:
                state = "Default, muted" if current else "Muted"
            key = str(len(choices))
            choices[key] = kind, name
            description = FILTERS.get(name, device["description"] or name)
            rows.extend((key, label, " ".join(description.split()) or name, state))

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
    if mic:
        mute = "Unmute mic" if mic["mute"] else "Mute mic"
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
    if mic and choice == mute:
        if pactl("get-default-source").strip() == mic["name"]:
            pactl("set-source-mute", mic["name"], "0" if mic["mute"] else "1")
    elif result.returncode == 0 and choice in choices:
        kind, name = choices[choice]
        if kind == "source":
            # A mute key may have been pressed while the dialog was open.
            current = pactl("get-default-source").strip()
            if any(d["mute"] for d in devices(kind) if d["name"] == current):
                pactl("set-source-mute", name, "1")
        pactl(f"set-default-{kind}", name)
    else:
        return False
    return True


try:
    while choose():
        pass
except (OSError, ValueError, subprocess.CalledProcessError) as error:
    message = getattr(error, "stderr", None) or str(error)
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
