"""Native module renders and harmless command-flow regression checks.

Run with --nixpkgs SOURCE --home-manager SOURCE --scratch DIR.
Optional --root tests unapplied copies; --repo supplies their library.
"""

import argparse
import json
import os
import runpy
import shutil
import subprocess
import sys
import tempfile
from datetime import UTC
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
for option in ("nixpkgs", "home-manager", "scratch"):
    parser.add_argument("--" + option, type=Path, required=True)
parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
parser.add_argument("--repo", type=Path)
parser.add_argument("--niri-bin", type=Path)
parser.add_argument("--sway-bin", type=Path)
parser.add_argument("--lua-bin", type=Path)
args = parser.parse_args()
scratch = args.scratch.resolve()
scratch.mkdir(parents=True, exist_ok=True)
root = args.root.resolve()
repo = (args.repo or root).resolve()


def evaluate(tree):
    values = {
        "nixpkgs": args.nixpkgs,
        "homeManager": args.home_manager,
        "root": tree,
        "repo": repo,
    }
    expr = (
        "import (builtins.toPath "
        + json.dumps(str(root / "tests/graphical-commands.nix"))
        + ") { "
    )
    expr += (
        " ".join(
            k + " = builtins.toPath " + json.dumps(str(v.resolve())) + ";"
            for k, v in values.items()
        )
        + " }"
    )
    return json.loads(
        subprocess.check_output(
            ["nix", "eval", "--impure", "--json", "--expr", expr], text=True
        )
    )


data = evaluate(root)
(scratch / "rendered.json").write_text(json.dumps(data, indent=2))
bin_dir = scratch / "bin"
bin_dir.mkdir(exist_ok=True)
log = scratch / "calls.jsonl"
stub = bin_dir / "stub"
stub.write_text(
    "#!"
    + sys.executable
    + "\n"
    + """
import json, os, sys, time
from pathlib import Path
name = Path(sys.argv[0]).name
payload = sys.stdin.read() if name in ("rofi", "cliphist", "wl-copy", "satty", "swappy") else ""
if name == "zenity" and "LINKS" in os.environ and "--info" not in sys.argv:
    payload = sys.stdin.read()
call = dict(name=name, argv=sys.argv[1:], stdin=payload, display=os.environ.get("WAYLAND_DISPLAY"))
if name == "wl-copy":
    lock = Path(os.environ["XDG_RUNTIME_DIR"]) / "record_screen" / "lock"
    call["recorder_lock"] = any(fd.resolve() == lock for fd in Path("/proc/self/fd").iterdir())
with open(os.environ["CALL_LOG"], "a") as out:
    out.write(json.dumps(call) + "\\n")
if name == "pkill":
    sys.exit(int(os.environ.get("PKILL_RESULT", "1")))
elif name == "systemctl" and sys.argv[1:] == ["--user", "is-active", "--quiet", "meeting-mode.service"]:
    sys.exit(0 if os.environ["MEETING_ACTIVE"] == "true" else 3)
elif name == "systemctl" and sys.argv[1:] == ["--user", "start", "hyprland-session.target"]:
    sys.exit(int(os.environ.get("SESSION_START_STATUS", "0")))
elif name == "systemctl" and sys.argv[1:] == ["hibernate"]:
    sys.exit("Hibernation unavailable")
elif name == "niri" and "SHOT_CHANNEL" in os.environ:
    channel = Path(os.environ["SHOT_CHANNEL"])
    if sys.argv[-1] == "focused-window":
        print(json.dumps({"id":42, "layout":{"tile_pos_in_workspace_view":None}}))
    elif sys.argv[-1] == "event-stream":
        print('{"WorkspacesChanged":{}}', flush=True)
        print(channel.read_text(), flush=True)
    elif "--path" in sys.argv:
        image = Path(sys.argv[sys.argv.index("--path") + 1])
        image.write_text("window")
        channel.write_text(json.dumps({"ScreenshotCaptured":{"path":str(image)}}))
elif name == "niri" and "DISPLAY_LAYOUT" in os.environ:
    # Unplug the secondary output as soon as the preview disables it.
    disconnected = '"off"' in Path(os.environ["CALL_LOG"]).read_text()
    if sys.argv[-1] == "outputs":
        outputs = json.loads(os.environ["DISPLAY_LAYOUT"])
        if disconnected:
            del outputs["DP-2"]
        print(json.dumps(outputs))
    else:
        missing = disconnected and "DP-2" in sys.argv and "off" not in sys.argv
        print(json.dumps("OutputWasMissing" if missing else "Applied"))
elif name == "hyprctl" and sys.argv[1] == "eval" and "MONITORS" in os.environ:
    print("ok")
elif name in ("niri", "swaymsg", "hyprctl") and "MONITORS" in os.environ:
    print(os.environ["MONITORS"])
elif name == "niri" and sys.argv[1:] == ["msg", "--json", "event-stream"]:
    for _ in range(200):
        if '"swaybg"' in Path(os.environ["CALL_LOG"]).read_text():
            break
        time.sleep(0.01)
    else:
        sys.exit(1)
    print('{"WorkspacesChanged": {}}')
    print('{"WorkspaceActivated": {"id": 2}}')
elif name == "niri":
    print("Hex: #aabbcc")
elif name == "tailscale":
    print(os.environ.get("TAILSCALE_IP", ""))
    sys.exit(int(os.environ.get("TAILSCALE_STATUS", "0")))
elif name == "swaymsg":
    print(json.dumps({"nodes": [{"app_id": "test", "focused": not os.environ.get("NO_FOCUS"), "name": "spaces and " + chr(34) + "quotes", "rect": {"x": 1, "y": 2, "width": 30, "height": 40}}]}))
elif name == "slurp":
    if os.environ.get("CANCEL"):
        sys.exit(1)
    print("1,2 30x40")
elif name == "desktop-capture":
    os.execvp("bash", ["bash", os.environ["CAPTURE_SCRIPT"], *sys.argv[1:]])
elif name in ("hyprshot", "grimblast"):
    print("image")
elif name == "grim":
    if os.environ.get("CAPTURE_ERROR"):
        sys.exit(1)
    if sys.argv[-1] == "-":
        print("image")
    else:
        Path(sys.argv[-1]).write_text("image")
elif name == "brightnessctl":
    print("panel,backlight,2,50%,4")
elif name == "desktop-audio" and sys.argv[1:]:
    os.execv(sys.executable, [sys.executable, "-I", os.environ["AUDIO_SCRIPT"], *sys.argv[1:]])
elif name == "pactl":
    filters = ["effect_output.echo-cancel", "effect_output.rnnoise"]
    if sys.argv[1] == "get-default-source":
        print(os.environ.get("MIC", "yeti"))
    elif sys.argv[1] == "get-source-volume":
        print("Volume: mono: 39322 /  " + os.environ.get("MIC_LEVEL", "60") + "% / -13.31 dB")
    elif sys.argv[1] == "get-sink-mute":
        print("Mute: yes")
    elif sys.argv[-1] == "info":
        print(json.dumps(dict(default_sink_name="desk", default_source_name="yeti")))
    elif sys.argv[-1] == "sinks":
        print(json.dumps([dict(name=n, description=n, mute=False, properties={})
                          for n in ["desk", "phones"]]))
    elif sys.argv[-1] == "sources":
        print(json.dumps([dict(index=i, name=n, description=n, mute=i==0, properties={})
                          for i, n in enumerate(["yeti", *filters])]))
    elif sys.argv[-1] == "source-outputs":
        print(json.dumps([{"source":i, "properties":{"node.name": n.replace("output", "input")}}
                          for i, n in enumerate(filters)]))
elif name == "busctl" and "--json=short" in sys.argv:
    print(os.environ["BUS_REPLY"])
elif name == "nmcli":
    if sys.argv[-1] == "device":
        print("wifi")
    elif sys.argv[-1] == "wifi":
        print("enabled")
    elif sys.argv[-1] == "connection":
        print("id:802-11-wireless:no:Test: guest")
elif name == "notify-send" and "--print-id" in sys.argv:
    print("42")
    print(os.environ.get("ACTION", ""))
elif name == "wpctl" and sys.argv[1] == "get-volume":
    print("Volume: 0.50 [MUTED]")
elif name == "wl-screenrec":
    Path(sys.argv[sys.argv.index("-f") + 1]).write_text("video")
elif name == "networkctl" and sys.argv[1] == "--json=short":
    if not os.environ["LINKS"]:
        sys.exit(1)
    if sys.argv[2] == "list":
        print(os.environ["LINKS"])
    else:
        links = json.loads(os.environ["LINKS"])["Interfaces"]
        link = next(item for item in links if str(item["Index"]) == sys.argv[3])
        print(os.environ.get("LINK_STATUS", json.dumps(link)))
elif name == "networkctl" and "--no-ask-password" in sys.argv and os.environ.get("AUTH_CHALLENGE"):
    sys.exit("io.systemd.InteractiveAuthenticationRequired")
elif name in ("networkctl", "resolvectl") and "NETWORK_ERROR" in os.environ:
    sys.exit(os.environ["NETWORK_ERROR"])
elif name == "ip":
    print("eth0 UP 192.0.2.2/24")
elif name == "zenity":
    if "--file-selection" in sys.argv and "DIALOGS" not in os.environ:
        print(Path.home() / "capture.mp4")
    elif "DIALOGS" in os.environ:
        with open(os.environ["CALL_LOG"]) as calls:
            step = sum(json.loads(line)["name"] == name for line in calls) - 1
        response, code = json.loads(os.environ["DIALOGS"])[step]
        print(response)
        sys.exit(code)
    elif "CHOICE" in os.environ:
        print(os.environ["CHOICE"])
    elif "--info" not in sys.argv:
        sys.exit(1)
elif name == "cliphist":
    if sys.argv[1] == "list":
        print("41\\tfirst\\x00\\x08\\n42\\tpre\\x0bview\\x1f\\x7f")
    else:
        print("decoded:" + payload.split("\\t")[0], end="")
elif name == "rofi":
    print(payload.splitlines()[1])
"""
)
stub.chmod(0o755)
for name in set(data["packages"]) - {"jq"} | {
    "kitty",
    "cliphist",
    "rofi",
    "magick",
    "satty",
    "swappy",
    "killall",
    "swaymsg",
    "hyprctl",
    "wl-screenrec",
    "swayosd-client",
    "desktop-audio",
    "desktop-capture",
    "hyprshot",
    "display-profiles",
    "meeting-mode",
    "wpctl",
    "wayland-session-stop",
    "pkill",
    "loginctl",
}:
    path = bin_dir / name
    if not path.exists():
        path.symlink_to(stub.name)
env = {
    "HOME": str(scratch),
    "AUDIO_SCRIPT": str(root / "modules/home/suites/wlroots/scripts/desktop-audio.py"),
    "CAPTURE_SCRIPT": str(
        root / "modules/home/suites/wlroots/scripts/desktop-capture.sh"
    ),
    **data["capture"],
    "CAPTURE_DIR": str(scratch / "My Pictures" / "screenshots"),
    "XDG_RUNTIME_DIR": str(scratch),
    "PATH": str(bin_dir) + ":" + os.environ["PATH"],
    "CALL_LOG": str(log),
    "WAYLAND_DISPLAY": "wayland-test",
}
# Relocate only executable store references. Every dispatched executable is inert.
replacements = dict(data["packages"])
jq_link = bin_dir / "jq"
if not jq_link.exists():
    jq = shutil.which("jq")
    assert jq is not None, "jq is required"
    jq_link.symlink_to(jq)
for argv in data["niri"]["argv"].values():
    if len(argv) == 3 and argv[:2] == ["sh", "-c"]:
        import re

        for path in re.findall(r"/nix/store/[^\s;|]+/bin/(?:wl-copy|magick)", argv[2]):
            replacements[Path(path).name] = path


def relocate(command):
    for name, path in replacements.items():
        command = command.replace(path, str(bin_dir / name))
    # The color picker writes nothing through the stub, but keep scratch paths local.
    return command.replace("/tmp/color.png", str(scratch / "color.png"))


def load_script(name, executable, dependencies=(), *, runtime_inputs=()):
    drv = next(p for p in data["shellDerivations"] if p.endswith(f"-{name}.drv"))
    output = json.loads(subprocess.check_output(["nix", "derivation", "show", drv]))
    definition = next(iter(output.get("derivations", output).values()))
    text = definition.get("structuredAttrs", definition["env"])["text"]
    for dependency in dependencies:
        assert data["packages"][dependency] in text, dependency
    # writeShellApplication prefixes PATH with its runtime inputs.
    for directory in {Path(data["packages"][tool]).parent for tool in runtime_inputs}:
        assert f"{directory}:" in text, directory
        text = text.replace(f"{directory}:", f"{bin_dir}:")
    script = bin_dir / name
    script.write_text(relocate(text))
    script.chmod(0o755)
    replacements[name] = executable
    return [executable]


def run(command, extra=None, check=True):
    log.write_text("")
    if isinstance(command, list):
        command = [relocate(x) for x in command]
    else:
        command = relocate(command)
        subprocess.run(["/bin/sh", "-n", "-c", command], check=True)
        command = ["/bin/sh", "-c", command]
    result = subprocess.run(
        command,
        env=env | (extra or {}),
        text=True,
        capture_output=True,
        check=False,
    )
    calls = [json.loads(line) for line in log.read_text().splitlines()]
    if check:
        assert result.returncode == 0, (command, result.stderr)
    return result, calls


# A display can drop its previous timing when its on-screen refresh setting changes.
layout = [
    {
        "name": name,
        "mode": {"width": width, "height": 1080, "refresh": refresh},
        "position": {"x": x, "y": 0},
        "scale": 1,
        "hyprland": {
            "position": {"x": x, "y": 0},
            "scale": 1,
            "vrr": 2,
            "bitdepth": 10,
        },
    }
    for name, width, x, refresh in (("DP-1", 2560, 0, None), ("DP-2", 1920, 2560, 60))
]
observed = {
    o["name"]: {"current_mode": 0, "modes": [o["mode"]], "logical": {"scale": 1}}
    for o in layout
}
load_script(
    "confirm-notification",
    data["swaync"]["confirmation"],
    runtime_inputs=("notify-send", "busctl"),
)
profiles = root / "modules/home/system/display/display-profiles.py"
monitors = [
    dict(o["mode"], name=o["name"], disabled=False, dpmsStatus=True, scale=1)
    for o in layout
]
_, calls = run(
    [sys.executable, str(profiles), json.dumps(layout), "default"],
    {"XDG_CURRENT_DESKTOP": "Hyprland", "MONITORS": json.dumps(monitors)},
)
rules = [c["argv"][1] for c in calls if c["argv"][0] == "eval"]
assert 'mode="preferred"' in rules[0] and 'mode="1920x1080@60"' in rules[1], rules

# A canceled preview must clear the off flag even for an unplugged Niri output.
for flags, reply, last in (
    ([], "", "on"),
    (["--inline"], "cancel", "on"),
    (["--inline"], "accept", "off"),
    (["--inline"], "", "on"),
):
    _, calls = run(
        [sys.executable, str(profiles), json.dumps(layout), *flags, "ultrawide"],
        {
            "XDG_CURRENT_DESKTOP": "niri",
            "DISPLAY_LAYOUT": json.dumps(observed),
            "ACTION": reply,
        },
    )
    assert [c["argv"][4] for c in calls if "DP-2" in c["argv"]][-1] == last
    assert next(c["argv"][-1] for c in calls if "mode" in c["argv"]) == "auto"
    if flags:
        assert not any(c["name"] == "zenity" for c in calls)
        assert any("--action=accept=Keep" in c["argv"] for c in calls)
    else:
        assert any(
            c["name"] == "zenity" and "--default-cancel" in c["argv"] for c in calls
        )

# Stale sockets must not direct dictation hooks to a different compositor.
for desktop, tool, reset in (
    ("Hyprland", "hyprctl", "reset"),
    ("sway", "swaymsg", "default"),
    ("niri", None, None),
):
    for mode in ("voxtype_suppress", "reset"):
        _, calls = run(
            ["bash", str(root / "modules/home/services/voxtype/mode.sh"), mode],
            {"XDG_CURRENT_DESKTOP": desktop, "HYPRLAND_INSTANCE_SIGNATURE": "test"},
        )
        if tool is None:
            assert not calls
        else:
            assert [c["name"] for c in calls] == [tool]
            assert (reset if mode == "reset" else mode) in calls[0]["argv"][-1]

apps = ["vicinae open", "anyrun", "walker", "sherlock", "rofi -show drun"]
dmenus = [
    "vicinae dmenu",
    "anyrun --show-results-immediately true",
    "walker --stream",
    "sherlock",
    "rofi -dmenu",
]
assert len(data["launcherCases"]) == len(apps) + 1
for skip, case in enumerate(data["launcherCases"]):
    preferred = skip if skip < len(apps) else -1  # Rofi fallback, no app bindings.
    assert case["appCommands"] == apps[skip:]
    assert case["defaultAppCommand"] == apps[preferred]
    assert case["dmenuCommand"] == dmenus[preferred]

assert data["niri"]["argv"]["Ctrl+Space"] == ["rofi", "-show", "drun"]
assert "Alt+Space" not in data["niri"]["argv"]
expected = {
    "Mod+Shift+Return": ["kitty", "zellij"],
    "Mod+E": ["kitty", "yazi"],
    "Mod+T": ["kitty", "btop"],
    "Mod+N": ["swaync-client", "-t", "-sw"],
    "Mod+I": ["notify-send", "niri", "No window inspector configured"],
    "Ctrl+Shift+B": ["killall", "-SIGUSR1", ".waybar-wrapped"],
}
for key, argv in expected.items():
    assert data["niri"]["argv"][key] == argv
    _, calls = run(argv)
    assert calls[-1]["argv"] == argv[1:]
for key in ("Mod+V", "Mod+Shift+P"):
    argv = data["niri"]["argv"][key]
    assert argv[:2] == ["sh", "-c"]
    subprocess.run(["/bin/sh", "-n", "-c", argv[2]], check=True)
    _, calls = run(argv)
    if key == "Mod+V":
        preview = next(c["stdin"] for c in calls if c["name"] == "rofi")
        assert preview == "41\tfirst\n42\tpreview\n", repr(preview)
        assert calls[-1]["name"] == "wl-copy"
        assert calls[-1]["stdin"] == "decoded:42"
    else:
        assert calls[-1]["name"] == "notify-send"
        assert calls[-1]["argv"][:2] == ["Color Code:", "#aabbcc"]

for modifier, target in (("", "area"), ("Alt+", "window"), ("Mod+", "screen")):
    for extra, action in (("", "copy"), ("Shift+", "save")):
        assert data["niri"]["argv"][modifier + extra + "Print"] == [
            "desktop-capture",
            target,
            action,
        ]
assert data["niri"]["argv"]["Ctrl+Alt+Print"] == ["desktop-capture", "area", "annotate"]
assert data["niri"]["argv"]["Mod+S"] == ["record_screen", "options"]
assert data["niri"]["argv"]["Mod+Shift+S"] == ["record_screen", "stop"]

binds = data["sway"]["binds"]
assert binds["Control+Space"] == "exec run-as-service rofi -show drun"
assert r"tr -d '\\000-\\010\\013-\\037\\177' | rofi -dmenu" in binds["Mod4+v"]
assert not data["niri"]["emptyWallpaperUnit"]
levels = root / "modules/home/suites/wlroots/scripts/desktop-level.sh"
for key, action, change in (
    (
        "XF86MonBrightnessUp",
        "brighter",
        "brightnessctl --class=backlight --machine-readable set 5%+",
    ),
    (
        "XF86MonBrightnessDown",
        "dimmer",
        "brightnessctl --class=backlight --machine-readable set 5%-",
    ),
    ("XF86AudioRaiseVolume", "up", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 2.5%+"),
    ("XF86AudioLowerVolume", "down", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 2.5%-"),
    ("XF86AudioMute", "mute", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),
    ("XF86AudioMicMute", "mic", "desktop-audio mic"),
):
    argv = ["desktop-level", action]
    assert data["niri"]["argv"][key] == argv
    repeat = action not in ("mute", "mic")
    sway_key = key if repeat else f"--no-repeat {key}"
    assert binds[sway_key] == "exec " + " ".join(argv)
    assert f"{key} repeat={str(repeat).lower()}" in data["niri"]["kdl"]
    _, calls = run(["bash", "-eu", str(levels), action])
    assert [calls[0]["name"], *calls[0]["argv"]] == change.split()
    assert calls[-1]["name"] == "swayosd-client"
    _, dispatch, flags = next(
        b["_args"] for b in data["hyprland"]["levels"] if b["_args"][0] == key
    )
    assert dispatch["expr"] == f'hl.dsp.exec_cmd("run-as-service {" ".join(argv)}")'
    assert flags.get("locked", False) == (action != "mic")
    assert flags.get("repeating", False) == repeat
assert binds["--no-repeat Mod4+Shift+m"] == "exec desktop-level mic"
assert "Mod+Shift+M repeat=false" in data["niri"]["kdl"]
assert binds["Mod4+u"] == "output * power on"
for workspace in range(1, 11):
    digit = workspace % 10
    target = str(workspace) if workspace < 10 else workspace
    niri = data["niri"]["workspaces"]
    for mods in ("Mod", "Ctrl+Alt"):
        assert niri[f"{mods}+{digit}"]["focus-workspace"] == target
    for mods in ("Mod+Ctrl", "Mod+Shift", "Ctrl+Alt+Super"):
        assert niri[f"{mods}+{digit}"]["move-column-to-workspace"] == target
    assert binds[f"Control+Alt+{digit}"] == f"workspace number {workspace}"
    for modifiers in ("Control+Alt+Shift", "Mod4+Shift"):
        assert (
            binds[f"{modifiers}+{digit}"]
            == f"move container to workspace number {workspace}"
        )
assert data["sway"]["grace"] == 300
for key, argv in (("Mod4+l", []), ("Mod4+Control+l", ["--grace", "0"])):
    command = binds[key].removeprefix("exec ")
    assert binds[key] in data["sway"]["rendered"]
    _, calls = run(command)
    assert calls[-1]["name"] == "swaylock" and calls[-1]["argv"] == argv
for status, expected_names in (("0", ["pkill"]), ("1", ["pkill", "swaylock"])):
    _, calls = run(
        binds["Mod4+BackSpace"].removeprefix("exec "), {"PKILL_RESULT": status}
    )
    assert [c["name"] for c in calls] == expected_names
    assert calls[-1]["display"] == "wayland-test"
_, calls = run(binds["Mod4+i"].removeprefix("exec "))
assert calls[-1]["name"] == "notify-send"
assert calls[-1]["argv"][0] == "Window Info"
assert json.loads(calls[-1]["argv"][1])["name"] == 'spaces and "quotes'

startup = next(
    s["command"] for s in data["sway"]["startup"] if "wayvnc" in s["command"]
)
wrapper, executable = startup.split()
assert wrapper == "run-as-service"
vnc = load_script("sway-start-wayvnc", executable, ("tailscale", "wayvnc"))
_, calls = run(vnc, {"TAILSCALE_IP": "100.64.0.10"})
assert [(c["name"], c["argv"]) for c in calls] == [
    ("tailscale", ["ip", "--4"]),
    ("wayvnc", ["100.64.0.10"]),
]
for overrides in (
    {"TAILSCALE_IP": ""},
    {"TAILSCALE_STATUS": "1", "TAILSCALE_IP": "100.64.0.10"},
):
    result, calls = run(vnc, overrides, check=False)
    assert result.returncode != 0 and [c["name"] for c in calls] == ["tailscale"]

for binding, action in (
    ("Print", "save"),
    ("Control+Print", "copy"),
    ("Alt+Print", "annotate"),
):
    assert binds[binding] == f"exec desktop-capture window {action}"
hypr_capture = {
    b["_args"][0]: b["_args"][1]["expr"] for b in data["hyprland"]["capture"]
}
for key, command in (
    ("w", "desktop-capture window copy"),
    ("Shift+a", "desktop-capture area save"),
    ("Alt+s", "desktop-capture screen annotate"),
    ("o", "record_screen options"),
    ("x", "record_screen stop"),
):
    assert f"bindsym {key} exec {command}, mode default" in data["sway"]["rendered"]
    key = key.replace("Shift+", "SHIFT + ").replace("Alt+", "ALT + ")
    assert f"run-as-service {command}" in hypr_capture[key]

shortcut_rows = runpy.run_path(
    str(root / "modules/home/programs/graphical/launchers/vicinae/shortcuts.py")
)["rows"]
for desktop, groups, expected_row in (
    ("sway", {"": binds}, "Super+Shift+M  |  Mute microphone"),
    ("niri", {"": data["niri"]["workspaces"]}, "Super+0  |  focus workspace 10"),
    (
        "hyprland",
        {
            "": [["SUPER + S", {"expr": 'hl.dsp.submap("screenshot")'}]],
            "screenshot": [b["_args"] for b in data["hyprland"]["capture"]],
        },
        "Super+S then Alt+S  |  [screenshot] Annotate display screenshot",
    ),
):
    rows = list(
        shortcut_rows(desktop, groups, {"desktop-level mic": "Mute microphone"})
    )
    assert expected_row in rows, (desktop, rows)

recover = load_script(
    "hyprland-session-recover",
    data["hyprland"]["recoveryCallback"]["expr"].split('"')[1],
    runtime_inputs=("dbus-update-activation-environment", "systemctl", "logger"),
)
with tempfile.TemporaryDirectory(dir=scratch) as runtime:
    session = {"XDG_RUNTIME_DIR": runtime, "HYPRLAND_INSTANCE_SIGNATURE": "fixture"}
    lock = Path(runtime) / "hypr/fixture/hyprland.lock"
    lock.parent.mkdir(parents=True)
    lock.write_text(f"{os.getpid()}\n")
    assert not run(recover, session)[1]
    with subprocess.Popen(
        [sys.executable, "-c", "import sys; sys.stdin.read()", "--safe-mode"],
        stdin=subprocess.PIPE,
    ) as compositor:
        lock.write_text(f"{compositor.pid}\n")
        result, calls = run(
            recover, session | {"SESSION_START_STATUS": "1"}, check=False
        )
        assert result.returncode != 0 and calls[-1]["name"] == "logger"
        _, calls = run(recover, session)
        assert [c["name"] for c in calls] == [
            "dbus-update-activation-environment",
            "systemctl",
            "notify-send",
        ]
        assert not run(recover, session)[1]

watcher = load_script(
    "niri-wallpaper-watch", data["niri"]["wallpaperExec"][0], ("niri", "jq", "swaybg")
)
_, calls = run(watcher)
assert [c["argv"] for c in calls if c["name"] == "niri"] == [
    ["msg", "--json", "event-stream"]
]
assert [c["argv"] for c in calls if c["name"] == "swaybg"] == [
    ["-o", "DP-3", "-i", path, "-o", "DP-1", "-i", path, "-m", "fill"]
    for path in ("/fixture/first wallpaper.png", '/fixture/second "wallpaper".png')
]
panel = data["swaync"]
service_env = dict(entry.split("=", 1) for entry in panel["Environment"])
assert {panel["profileDirectory"] + "/bin", "/run/current-system/sw/bin"} <= set(
    service_env["PATH"].split(":")
)
widgets = panel["settings"]["widget-config"]
keyboard = widgets["backlight#KB"]
replacements["keyboard-led"] = (
    f"/sys/class/{keyboard['subsystem']}/{keyboard['device']}/brightness"
)
start = load_script("start-swaync", panel["start"], ("swaync",))
led = bin_dir / "keyboard-led"
led.unlink(missing_ok=True)
_, calls = run(start)
assert calls[0]["argv"][0] == "--config" and calls[0]["argv"][1].endswith(
    "-swaync-no-keyboard.json"
)
led.touch()
_, calls = run(start)
assert calls[0]["name"] == "swaync" and not calls[0]["argv"]

menus = widgets["menubar"]
assert menus["stacked"] and "↗" not in json.dumps(widgets, ensure_ascii=False)
assert not {"menu#power", "menu#display"}.intersection(panel["fallback"])
screen, area, window, save, annotate = menus["menu#capture"]["actions"]
controls = menus["menu#session"]["actions-command"].split()[0]
load_script(
    "swaync-controls",
    controls,
    runtime_inputs=(
        "swaync-client",
        "systemctl",
        "nmcli",
        "notify-send",
    ),
)


def inline(menu, *selection, **extra):
    argv = menu["actions-command"].split()
    assert "/nix/store/" not in relocate(argv[0])
    result, calls = run([*argv, *selection], extra)
    assert not any(c["name"] in ("zenity", "wlogout") for c in calls)
    return json.loads(result.stdout), calls


def launch(action, **extra):
    command = action["command"]
    assert "/nix/store/" not in relocate(command), command
    _, calls = run(command, extra)
    assert (calls[0]["name"], calls[0]["argv"]) == ("swaync-client", ["-cp", "-sw"])
    return calls[1:]


speaker, mic, meeting = widgets["buttons-grid"]["actions"]
result, _ = run(speaker["update-command"])
assert result.stdout.strip() == "true"
level = widgets["slider#mic"]
assert level["max"] == level["max_limit"] == 100
for actual, shown in (("60", "60"), ("125", "100")):
    result, _ = run(level["cmd_getter"], {"MIC_LEVEL": actual})
    assert result.stdout.strip() == shown
_, (change,) = run(level["cmd_setter"].replace("$value", "42"))
assert change["argv"] == ["set-source-volume", "@DEFAULT_SOURCE@", "42%"]
assert meeting["command"] == "meeting-mode"
assert meeting["update-command"] == "meeting-mode status"
meeting_cmd = [
    "bash",
    "-eu",
    str(root / "modules/home/programs/graphical/addons/swaync/meeting-mode.sh"),
]
for active, action, label in (("false", "start", ""), ("true", "stop", "")):
    state = {"MEETING_ACTIVE": active}
    for query, expected_text in (("status", active), ("waybar", label)):
        result, calls = run([*meeting_cmd, query], state)
        assert result.stdout.strip() == expected_text and len(calls) == 1
    _, calls = run([*meeting_cmd, "toggle"], state)
    assert calls[1]["argv"] == ["--user", action, "meeting-mode.service"]
    assert [c["name"] for c in calls[2:]] == (
        ["desktop-audio"] if action == "start" else []
    )

    requested = "true" if action == "start" else "false"
    _, calls = run(meeting_cmd, state | {"SWAYNC_TOGGLE_STATE": requested})
    assert [c["name"] for c in calls] == ["systemctl", "systemctl"]
    assert calls[1]["argv"] == ["--user", action, "meeting-mode.service"]
    _, calls = run(speaker["command"], {"SWAYNC_TOGGLE_STATE": requested})
    assert calls[0]["argv"] == ["set-sink-mute", "@DEFAULT_SINK@", requested]

audio = menus["menu#audio"]
devices, _ = inline(audio)
assert [d["value"] for d in devices if d.get("active")] == ["sink:desk", "source:yeti"]
for device, writes in (
    ("sink:phones", [["set-default-sink", "phones"]]),
    (
        "source:effect_output.rnnoise",
        [
            ["set-source-mute", "effect_output.rnnoise", "1"],
            ["set-default-source", "effect_output.rnnoise"],
        ],
    ),
):
    _, calls = inline(
        audio, next(d["value"] for d in devices if d.get("value") == device)
    )
    assert [c["argv"] for c in calls if c["argv"][0].startswith("set-")] == writes
missing, calls = run(["desktop-audio", "inline", "sink:gone"], check=False)
assert missing.returncode and "no longer available" in missing.stderr
assert not any(c["name"] == "zenity" or c["argv"][0].startswith("set-") for c in calls)

for state, value in (("true", "1"), ("false", "0")):
    _, calls = run(mic["command"], {"SWAYNC_TOGGLE_STATE": state})
    assert ["set-source-mute", "yeti", value] in [c["argv"] for c in calls]

# The filter is open, but the physical mic feeding it is muted.
filtered = {"MIC": "effect_output.rnnoise"}
result, _ = run(mic["update-command"], filtered)
assert result.stdout.strip() == "true"
for cancel in (True, False):
    _, calls = run(
        ["bash", "-eu", str(levels), "mic"],
        filtered | {"DIALOGS": json.dumps([("", int(cancel))])},
    )
    dialog = next(c["argv"] for c in calls if c["name"] == "zenity")
    assert "--default-cancel" in dialog and "yeti" in " ".join(dialog)
    changed = [c["argv"][1:] for c in calls if c["argv"][:1] == ["set-source-mute"]]
    assert changed == ([] if cancel else [["yeti", "0"], [filtered["MIC"], "0"]])
    _, calls = run(
        mic["command"],
        filtered
        | {"SWAYNC_TOGGLE_STATE": "false", "ACTION": "cancel" if cancel else "accept"},
    )
    assert not any(c["name"] == "zenity" for c in calls)
    assert any("--action=accept=Unmute inputs" in c["argv"] for c in calls)
    assert [
        c["argv"][1:] for c in calls if c["argv"][:1] == ["set-source-mute"]
    ] == changed

network = panel["networkd"]
network_settings = load_script(
    "network-settings",
    network["actions-command"].split()[0],
    runtime_inputs=(
        "networkctl",
        "resolvectl",
        "ip",
        "zenity",
        "swaync-client",
        "notify-send",
    ),
)


def advanced_network(**extra):
    return run(network_settings, extra)[1]


links = [
    {"Index": 1, "Name": "lo", "Type": "loopback"},
    {"Index": 2, "Name": "eth0", "Type": "ether", "OperationalState": "no-carrier"},
    {
        "Index": 3,
        "Name": "eth1",
        "Type": "ether",
        "NetworkFile": "/etc/systemd/network/wired.network",
        "FlagsString": "up,broadcast,running,lower-up",
        "ActivationPolicy": "up",
        "DHCPv4Client": {"ClientIdentifier": [1]},
        "OperationalState": "routable",
        "AdministrativeState": "configured",
        "Addresses": [
            {"AddressString": "fe80::1", "Scope": 253, "PrefixLength": 64},
            {"AddressString": "192.0.2.2", "Scope": 0, "PrefixLength": 24},
        ],
        "Routes": [{"DestinationPrefixLength": 0, "GatewayString": "192.0.2.1"}],
        "DNS": [{"AddressString": "192.0.2.53", "ConfigSource": "DHCPv4"}],
    },
]
# Zenity returns extra buttons with a nonzero status. Refresh, select, go back, close.
query, chooser, refresh, updated, details, back, reopened = advanced_network(
    LINKS=json.dumps({"Interfaces": links}),
    DIALOGS=json.dumps([("Refresh", 1), ("3", 0), ("", 0), ("", 1)]),
)
assert query == refresh == back and chooser == updated == reopened
assert query["name"] == "networkctl" and query["argv"] == ["--json=short", "list"]
rows = chooser["argv"][chooser["argv"].index("--") + 1 :]
assert rows[:5] == ["3", "eth1", "Connected", "192.0.2.2", "Manage"]
assert rows[5:] == ["2", "eth0", "No carrier", "-", "View only"]
assert details["name"] == "zenity" and "eth0" not in details["stdin"]
for value in ("eth1", "192.0.2.2/24", "fe80::1/64", "192.0.2.1", "192.0.2.53"):
    assert value in details["stdin"]
_, empty = advanced_network(LINKS=json.dumps({"Interfaces": links[:1]}))
assert "--info" in empty["argv"]
_, fallback_query, summary = advanced_network(LINKS="")
assert fallback_query["name"] == "ip" and "192.0.2.2" in summary["stdin"]


def connection(link, *responses, **extra):
    calls = advanced_network(
        LINKS=json.dumps({"Interfaces": [link]}),
        DIALOGS=json.dumps([(str(link["Index"]), 0), *responses, ("", 1)]),
        **extra,
    )
    dialogs = [c for c in calls if c["name"] == "zenity"]
    writes = [
        [c["name"], *c["argv"]]
        for c in calls
        if c["name"] != "zenity" and c["argv"][0] != "--json=short"
    ]
    return dialogs, writes


active = links[-1]
offline = active | {"OperationalState": "off", "FlagsString": None}
override = active | {
    "DNS": [{"AddressString": "192.0.2.99", "ConfigSource": "runtime"}]
}
secure = {"AddressString": "2001:db8::53", "Port": 853, "ServerName": "dns.example"}
endpoint = "[2001:db8::53]:853#dns.example"
cancel, accept = ("", 1), ("", 0)
edit, reset, disconnect = ("Edit DNS", 1), ("Reset DNS", 1), ("Disconnect", 1)
for link, steps, expected in (
    (offline, [("Connect", 1)], ["networkctl", "up", "3"]),
    (active, [disconnect, accept], ["networkctl", "down", "3"]),
    (active, [("Renew DHCP", 1)], ["networkctl", "renew", "3"]),
    (
        active,
        [edit, ("192.0.2.54, 2001:db8::53", 0)],
        ["resolvectl", "dns", "3", "192.0.2.54", "2001:db8::53"],
    ),
    (
        active | {"DNS": [secure]},
        [edit, (f"{endpoint} 192.0.2.54", 0)],
        ["resolvectl", "dns", "3", endpoint, "192.0.2.54"],
    ),
    (override, [edit, reset, accept], ["resolvectl", "revert", "3"]),
):
    dialogs, writes = connection(link, *steps)
    assert writes == [expected], (steps, writes)
    assert "--text-info" in dialogs[-1]["argv"]
    for prompt in dialogs:
        if "--question" in prompt["argv"]:
            assert "--default-cancel" in prompt["argv"]

for steps in (
    [disconnect, cancel],
    [edit, cancel],
    [edit, reset, cancel],
    [edit, ("192.0.2.99", 0)],
):
    assert not connection(override, *steps)[1]
for link in (
    active | {"AdministrativeState": "unmanaged"},
    active | {"NetworkFile": None},
):
    dialogs, writes = connection(link, disconnect)
    assert not writes and not any(
        a.startswith("--extra-button") for a in dialogs[1]["argv"]
    )
for changed in ({"Name": "other"}, {"AdministrativeState": "unmanaged"}, {"DNS": []}):
    dialogs, writes = connection(
        active,
        edit,
        ("192.0.2.42", 0),
        accept,
        LINK_STATUS=json.dumps(active | changed),
    )
    assert not writes and "--error" in dialogs[-2]["argv"]
for invalid in ("", "--help", "192.0.2.1 300.0.0.1"):
    dialogs, writes = connection(active, edit, (invalid, 0), accept, cancel)
    assert not writes and "--error" in dialogs[3]["argv"]
    assert f"--entry-text={invalid}" in dialogs[4]["argv"]
dialogs, writes = connection(
    active, ("Renew DHCP", 1), accept, NETWORK_ERROR="Permission denied"
)
assert "--text=Permission denied" in dialogs[-2]["argv"]

wired = {"LINKS": json.dumps({"Interfaces": links})}
rows, _ = inline(network, **wired)
assert [r["label"] for r in rows] == [
    "eth1: Connected   192.0.2.2",
    "Renew DHCP",
    "Disconnect",
]
updated, calls = inline(network, rows[1]["value"], **wired)
assert "DHCP renewal requested" in updated[0]["label"]
assert [c["argv"] for c in calls if c["argv"][0] != "--json=short"] == [
    ["--no-ask-password", "renew", "3"]
]
prompt, calls = inline(network, rows[2]["value"], **wired)
assert all(c["argv"][0] == "--json=short" for c in calls)
for button, expected in zip(
    prompt[1:], ([], [["--no-ask-password", "down", "3"]]), strict=True
):
    _, calls = inline(network, button["value"], **wired)
    assert [c["argv"] for c in calls if c["argv"][0] != "--json=short"] == expected
stale, calls = run(
    [*network["actions-command"].split(), prompt[-1]["value"]],
    wired | {"LINK_STATUS": json.dumps(active | {"Name": "other"})},
    check=False,
)
assert stale.returncode and all(c["argv"][0] == "--json=short" for c in calls)

for challenge in ("", "1"):
    denied, calls = run(
        [*network["actions-command"].split(), prompt[-1]["value"]],
        wired | {"AUTH_CHALLENGE": challenge, "NETWORK_ERROR": "Permission denied"},
        check=False,
    )
    assert denied.returncode
    if challenge:
        close, refresh, retry, notice = calls[3:]
        assert close["name"] == "swaync-client" and close["argv"] == ["-cp", "-sw"]
        assert refresh == calls[1] and retry["argv"] == ["down", "3"]
        assert (
            notice["name"] == "notify-send" and "--urgency=critical" in notice["argv"]
        )
    else:
        assert len(calls) == 3 and calls[-1]["argv"] == [
            "--no-ask-password",
            "down",
            "3",
        ]

nm = menus["menu#network"]
rows, _ = inline(nm)
assert rows[0]["active"] and "Test: guest" in rows[1]["label"]
_, calls = inline(nm, rows[1]["value"])
assert any(c["argv"][-4:] == ["connection", "up", "uuid", "id"] for c in calls)

adapter = "/org/bluez/hci0"
paired = adapter + "/dev_1"
objects = {
    adapter: {"org.bluez.Adapter1": {"Powered": {"data": True}}},
    paired: {
        "org.bluez.Device1": {
            "Adapter": {"data": adapter},
            "Alias": {"data": "Studio & Desk"},
            "Paired": {"data": True},
            "Connected": {"data": False},
        }
    },
}
bluez = json.dumps({"data": [objects]})
bt = menus["menu#paired"]
rows, _ = inline(bt, BUS_REPLY=bluez)
assert rows[0]["active"] and rows[1]["label"] == "Studio & Desk"
assert rows[1]["action"] == "Connect"
_, calls = inline(bt, rows[1]["value"], BUS_REPLY=bluez)
assert calls[1]["argv"][-3:] == [paired, "org.bluez.Device1", "Connect"]
prompt, calls = inline(bt, rows[0]["value"], BUS_REPLY=bluez)
assert len(calls) == 1
_, calls = inline(bt, prompt[-1]["value"], BUS_REPLY=bluez)
assert calls[1]["argv"][-3:] == ["Powered", "b", "false"]

session = menus["menu#session"]
rows, calls = inline(session)
assert not calls and rows[0]["value"] == "lock"
rejected, calls = run(
    [*session["actions-command"].split(), "confirm:unknown"], check=False
)
assert rejected.returncode and not calls
for action, command in (
    ("logout", ["wayland-session-stop"]),
    ("reboot", ["systemctl", "reboot"]),
    ("poweroff", ["systemctl", "poweroff"]),
):
    prompt, calls = inline(session, action)
    assert not calls and prompt[1]["label"] == "Cancel"
    assert not inline(session, prompt[1]["value"])[1]
    _, (close, execute) = inline(session, prompt[2]["value"])
    assert close["name"] == "swaync-client" and close["argv"] == ["-cp", "-sw"]
    assert [execute["name"], *execute["argv"]] == command

failed, calls = run([*session["actions-command"].split(), "hibernate"], check=False)
assert failed.returncode and [c["name"] for c in calls] == [
    "swaync-client",
    "systemctl",
    "notify-send",
]

power = menus["menu#power"]
profiles = {
    "ActiveProfile": {"data": "balanced"},
    "Profiles": {
        "data": [{"Profile": {"data": mode}} for mode in ("balanced", "power-saver")]
    },
}
ppd = json.dumps({"data": [profiles]})
rows, _ = inline(power, BUS_REPLY=ppd)
assert [r["value"] for r in rows] == ["balanced", "power-saver"]
assert [r["value"] for r in rows if r["active"]] == ["balanced"]
for row in rows:
    _, calls = inline(power, row["value"], BUS_REPLY=ppd)
    assert calls[1]["argv"][-3:] == ["ActiveProfile", "s", row["value"]]

for action, mode in zip(
    menus["menu#display"]["actions"],
    ("default", "ultrawide", "presentation"),
    strict=True,
):
    _, (call,) = run(action["command"])
    assert (call["name"], call["argv"]) == ("display-profiles", ["--inline", mode])

recording = menus["menu#clip"]["actions"]
presets = [
    [area_name, source]
    for area_name in ("screen", "area")
    for source in ("desktop", "microphone", "silent")
]
for action, mode in zip(recording, [*presets, ["stop"]], strict=True):
    (call,) = launch(action)
    assert (call["name"], call["argv"]) == ("record_screen", ["inline", *mode])

for desktop in ("sway", "niri", "Hyprland:wlroots"):
    display = {"focused": True, "name": "DP-2"}
    monitors = (
        display if desktop == "niri" else [{"focused": False, "name": "DP-1"}, display]
    )
    session_env = {
        "XDG_CURRENT_DESKTOP": desktop,
        "CAPTURE_HYPRLAND": "hyprshot",
        "HYPRLAND_INSTANCE_SIGNATURE": "stale",
    }
    calls = launch(screen, MONITORS=json.dumps(monitors), **session_env)
    assert calls[0]["argv"] == ["screen", "copy"]
    assert calls[-3]["argv"] == ["-o", "DP-2", "-"]
    assert calls[-2]["name"] == "wl-copy" and calls[-2]["stdin"] == "image\n"
    calls = launch(area, **session_env)
    assert calls[0]["argv"] == ["area", "copy"]
    assert calls[1]["name"] == (
        "hyprshot" if desktop.startswith("Hyprland") else "slurp"
    )
    assert calls[-2]["name"] == "wl-copy" and calls[-2]["stdin"] == "image\n"

assert data["capture"]["CAPTURE_DIR"] == "/home/fixture/Pictures/screenshots"
assert data["capture"]["CAPTURE_ANNOTATOR"] == "satty"
assert data["fallbackAnnotator"] == "swappy"
calls = launch(area, XDG_CURRENT_DESKTOP="Hyprland", CAPTURE_HYPRLAND="grimblast")
assert calls[1]["argv"] == ["--freeze", "save", "area", "-"]
sway = {"XDG_CURRENT_DESKTOP": "sway"}
calls = launch(window, **sway)
assert calls[0]["argv"] == ["window", "copy"]
assert calls[-3]["argv"] == ["-g", "1,2 30x40", "-"]
assert calls[-2]["name"] == "wl-copy"
for app, annotation_args in (("satty", ["--filename", "-"]), ("swappy", ["-f", "-"])):
    recipient = launch(annotate, CAPTURE_ANNOTATOR=app, **sway)[-1]
    assert (recipient["name"], recipient["argv"], recipient["stdin"]) == (
        app,
        annotation_args,
        "image\n",
    )

saved = Path(env["CAPTURE_DIR"])
before = set(saved.glob("*.png"))
for _ in range(2):
    calls = launch(save, **sway)
    assert not any(c["name"] == "wl-copy" for c in calls)
new = set(saved.glob("*.png")) - before
assert len(new) == 2
for path in new:
    assert path.stat().st_mode & 0o777 == 0o600 and path.read_text() == "image\n"
    path.unlink()

assert [c["name"] for c in launch(area, CANCEL="1", **sway)] == [
    "desktop-capture",
    "slurp",
]
for action, failure in ((area, "CAPTURE_ERROR"), (window, "NO_FOCUS")):
    result, calls = run(action["command"], sway | {failure: "1"}, check=False)
    assert result.returncode and not any(
        c["name"] in ("wl-copy", "notify-send") for c in calls
    )
# Tiled Niri windows have no screen-space position. Its screenshot event
# arrives after the file is written and Niri itself owns the clipboard.
with tempfile.TemporaryDirectory(dir=scratch) as tmp:
    channel = Path(tmp) / "shot"
    os.mkfifo(channel)
    niri_env = {
        "XDG_CURRENT_DESKTOP": "niri",
        "SHOT_CHANNEL": str(channel),
        "CAPTURE_DIR": tmp,
    }
    for mode in ("copy", "save", "annotate"):
        _, calls = run(["desktop-capture", "window", mode], niri_env)
        command = next(c["argv"] for c in calls if "screenshot-window" in c["argv"])
        assert command[:5] == ["msg", "action", "screenshot-window", "--id", "42"]
        assert not any(c["name"] in ("grim", "wl-copy") for c in calls)
        if mode == "copy":
            assert command[5:] == ["--write-to-disk", "false"]
        elif mode == "save":
            (png,) = Path(tmp).glob("*.png")
            assert png.read_text() == "window"
        else:
            assert calls[-1]["name"] == "satty" and calls[-1]["stdin"] == "window"

assert not list(scratch.glob("desktop-capture.*"))


# Run the recorder body with a private state directory and stubbed recording/save tools.
def check_recording(calls, target, device="@DEFAULT_MONITOR@"):
    (argv,) = (c["argv"] for c in calls if c["name"] == "wl-screenrec")
    assert argv[-2:] == target, argv
    if device is None:
        assert not any(arg.startswith("--audio") for arg in argv), argv
    else:
        assert "--audio" in argv and "--audio-device" in argv, argv
        assert argv[argv.index("--audio-device") + 1] == device, argv


recorder = scratch / "recorder.sh"
recorder.write_text(data["recorder"])
bash = ["bash", "-euo", "pipefail"]
record = bash + [str(recorder)]
screen = record + ["screen"]
size = {"width": 1920, "height": 1080}
monitors = [{"name": "DP-1", "focused": True, **size}]
for desktop, reply, tool in (
    ("niri", {"name": "DP-1", "current_mode": 1, "modes": [None, size]}, "niri"),
    (
        "sway",
        [{"focused": False}, {"name": "DP-1", "focused": True, "current_mode": size}],
        "swaymsg",
    ),
    ("Hyprland", monitors, "hyprctl"),
):
    _, calls = run(
        screen,
        {
            "XDG_CURRENT_DESKTOP": desktop,
            "MONITORS": json.dumps(reply),
            "NIRI_SOCKET": "stale",
        },
    )
    assert calls[0]["name"] == tool
    check_recording(calls, ["-o", "DP-1"])
    copy = next(c for c in calls if c["name"] == "wl-copy")
    assert copy["stdin"] == "video" and not copy["recorder_lock"], copy
_, calls = run(screen + ["HDMI-1", "1920", "1080"])
assert not any(c["name"] in ("niri", "swaymsg", "hyprctl") for c in calls)
check_recording(calls, ["-o", "HDMI-1"])
for reply in ("[]", "invalid", '[{"name":"DP-1","focused":true,"current_mode":{}}]'):
    result, calls = run(screen, {"SWAYSOCK": "test", "MONITORS": reply}, check=False)
    assert result.returncode and [c["name"] for c in calls] == [
        "swaymsg",
        "notify-send",
    ]

override = {"RECORD_SCREEN_AUDIO_DEVICE": "speakers.monitor"}
for choice, extra, target, device in (
    ("Screen|Desktop audio", {}, ["-o", "DP-1"], "@DEFAULT_MONITOR@"),
    ("Screen|Desktop audio", override, ["-o", "DP-1"], "speakers.monitor"),
    ("Area|Microphone", override, ["-g", "1,2 30x40"], "@DEFAULT_SOURCE@"),
    ("Screen|Silent", override, ["-o", "DP-1"], None),
):
    _, calls = run(
        record + ["options"],
        {"CHOICE": choice, "MONITORS": json.dumps(monitors), **extra},
    )
    check_recording(calls, target, device)

for target, source in presets:
    _, calls = run(
        record + ["inline", target, source], {"MONITORS": json.dumps(monitors)}
    )
    assert not any(c["name"] == "zenity" for c in calls)
    check_recording(
        calls,
        ["-o", "DP-1"] if target == "screen" else ["-g", "1,2 30x40"],
        {
            "desktop": "@DEFAULT_MONITOR@",
            "microphone": "@DEFAULT_SOURCE@",
            "silent": None,
        }[source],
    )

# Replacing a recording can open two save dialogs in the same second.
with tempfile.TemporaryDirectory(dir=scratch) as home:
    clips = Path(home) / "Videos/Recordings"
    pending = Path(home) / "record_screen/recording.mp4"
    pending.parent.mkdir()
    pending.write_text("first")
    rejected, calls = run(
        record + ["inline", "screen", "invalid"], {"XDG_RUNTIME_DIR": home}, check=False
    )
    assert rejected.returncode and not calls and pending.read_text() == "first"
    destination = clips / "same.mp4"
    dialogs = [(str(destination), 0), ("", 1)]
    fixed = bash + [
        "-c",
        'date() { echo same; }; source "$@"',
        "capture",
        str(recorder),
    ]
    isolated = {"HOME": home, "XDG_RUNTIME_DIR": home}
    run(
        fixed + ["screen", "DP-1", "1920", "1080"],
        isolated | {"DIALOGS": json.dumps(dialogs)},
    )
    assert (clips / "same-1.mp4").read_text() == "video"
    pending.write_text("third")
    run(
        record + ["stop"],
        isolated | {"DIALOGS": json.dumps([(str(destination.with_suffix("")), 0)])},
    )
    assert destination.read_text() == "first"
    assert (clips / "same-2.mp4").read_text() == "third"
    assert not pending.exists()
    pending.write_text("inline")
    _, calls = run(fixed + ["inline", "stop"], isolated)
    assert not any(c["name"] == "zenity" for c in calls)
    assert (clips / "same-3.mp4").read_text() == "inline" and not pending.exists()


# Use the test shell's own PID and output path in /proc, with a fixed elapsed time.
pid = scratch / "record_screen/pid"
video = pid.with_name("recording.mp4")
video.write_text("existing")
active = bash + [
    "-c",
    """
    kill() { exit 1; }
    pid="$XDG_RUNTIME_DIR/record_screen/pid"
    echo "$$" > "$pid"
    unset EPOCHSECONDS
    EPOCHSECONDS=$(( $(stat -c %Y "$pid") + ${ELAPSED:-0} ))
    source "$@"
    [[ $(<"$pid") == "$$" ]]
    """,
    str(video),
    str(recorder),
]
_, (chooser,) = run(active + ["options"])
assert chooser["name"] == "zenity" and "--forms" in chooser["argv"]
assert video.read_text() == "existing"
for seconds, elapsed in (("62", "01:02"), ("3723", "1:02:03")):
    result, calls = run(active + ["status"], {"ELAPSED": seconds})
    status = json.loads(result.stdout)
    assert not calls and status["class"] == "recording"
    assert status["text"] == f"● {elapsed}", status
for stale in (pid.read_text().strip(), str(os.getpid()), "invalid"):
    pid.write_text(stale + "\n")
    result, calls = run(record + ["status"])
    assert not calls and json.loads(result.stdout) == {"text": ""}
pid.unlink()
video.unlink()


def check_voxtype_ai():
    import importlib.util
    from datetime import datetime, timedelta

    path = root / "modules/home/services/voxtype/voxtype-ai.py"
    spec = importlib.util.spec_from_file_location("voxtype_ai", path)
    ai = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ai)
    state = scratch / "voxtype-ai-state"
    os.environ["XDG_STATE_HOME"] = str(state)
    notes = []
    ai.notify = lambda *message: notes.append(message)
    mode = {"instruction": "Rewrite.", "examples": [], "context": True, "timeout": 1}
    config = {
        "endpoint": "http://127.0.0.1:9/v1",
        "model": "fixture",
        "defaultMode": "prompt",
        "modes": {"prompt": mode},
        "appModes": [
            {"app": "^slack$", "title": None, "mode": "message"},
            {"app": "kitty", "title": "claude", "mode": "prompt"},
            {"app": "kitty", "title": None, "mode": "plain"},
        ],
        "history": {"enable": True, "retentionDays": 30},
    }

    # Per-app rules win, "plain" streams, and only the toggle enables the default.
    for app, title, requested, enabled, expected in (
        ("Slack", "", None, False, "message"),
        ("kitty", "claude code", None, False, "prompt"),
        ("kitty", "nvim", None, True, None),
        ("firefox", "", None, False, None),
        ("firefox", "", None, True, "prompt"),
        ("slack", "", "plain", True, None),
        ("firefox", "", "clean", False, "clean"),
    ):
        ai.ai_enabled = lambda enabled=enabled: enabled
        assert ai.resolve_mode(config, app, title, requested) == expected, app

    # Context is labeled and truncated; examples become chat turns.
    example = {"input": "um fix it", "output": "Fix it."}
    messages = ai.build_messages(
        mode | {"examples": [example]},
        "the words",
        {"app": "kitty", "selection": "x" * 5000, "clipboard": ""},
    )
    assert "Active app: kitty" in messages[0]["content"]
    assert "x" * 2001 not in messages[0]["content"]
    assert "Clipboard" not in messages[0]["content"]
    assert [m["role"] for m in messages] == ["system", "user", "assistant", "user"]
    assert messages[-1]["content"] == "the words"

    # An unreachable model types the raw transcript and says so.
    text, ok, _ = ai.rewrite(config, "prompt", "keep me")
    assert (text, ok) == ("keep me", False) and notes, notes
    ai.chat = lambda *_args, **_kwargs: "Rewritten."
    assert ai.rewrite(config, "prompt", "raw")[:2] == ("Rewritten.", True)

    # History prunes past retention and lists newest first.
    now = datetime(2026, 12, 17, tzinfo=UTC)
    entry = {"mode": "prompt", "app": "", "raw": "r", "text": "t", "ok": True}
    ai.append_history(config, entry | {"raw": "old"}, now - timedelta(days=40))
    ai.append_history(config, entry | {"raw": "first"}, now - timedelta(days=1))
    ai.append_history(config, entry | {"raw": "second"}, now)
    assert [e["raw"] for _, e in ai.numbered(ai.read_history())] == ["second", "first"]
    ai.append_history(config | {"history": {"enable": False}}, entry, now)
    assert len(ai.read_history()) == 2

    # The eval gate catches dropped technical terms and slow rewrites.
    raw = "update modules/home/default.nix and pass --no-link to nix build"
    summary, rows = ai.evaluate([raw], lambda r: ("Update default.nix.", True, 500))
    assert rows[0]["dropped"] == ["--no-link", "modules/home/default.nix"], rows
    assert not summary["pass"]
    summary, _ = ai.evaluate([raw], lambda r: (r[:-3], True, 900))
    assert summary["pass"], summary
    summary, _ = ai.evaluate([raw], lambda r: (r[:-3], True, 2500))
    assert not summary["pass"]


def check_privacy():
    privacy = runpy.run_path(
        str(root / "modules/home/programs/graphical/bars/waybar/modules/privacy.py")
    )
    payload = privacy["build_payload"]
    update = privacy["update_graph"]
    palette = privacy["theme_colors"]()
    danger = palette["danger"]
    warning = palette["warning"]
    mic = f"<span color='{danger}'>{privacy['ICON_MIC']}</span>"
    audio_unknown = f"<span color='{warning}'>{privacy['ICON_AUDIO_UNKNOWN']}</span>"
    cam = f"<span color='{danger}'>{privacy['ICON_CAM']}</span>"
    cam_unconfirmed = (
        f"<span color='{warning}'>{privacy['ICON_CAM_UNCONFIRMED']}</span>"
    )
    screen = f"<span color='{danger}'>{privacy['ICON_SCREEN']}</span>"
    hidden = {"text": "", "tooltip": ""}
    for media, source, role, expected in (
        ("Audio", {"media.class": "Audio/Source"}, "", mic),
        ("Audio", {"media.class": "Audio/Sink"}, "", ""),
        ("Audio", {"node.name": "speaker.monitor"}, "", ""),
        ("Audio", {"node.virtual": True}, "", audio_unknown),
        ("Video", {"node.name": "xdpw_1"}, "Camera", screen),
        ("Video", {"device.api": "v4l2"}, "Screen", cam),
        ("Video", {}, "", cam_unconfirmed),
    ):
        stream = {
            "media.class": f"Stream/Input/{media}",
            "media.role": role,
            "application.name": "<Chat>&",
        }
        graph = {
            1: {"state": "running", "props": source},
            2: {"state": "running", "props": stream},
        }
        link = {"state": "active", "output-node-id": 1, "input-node-id": 2}
        update(graph, [{"id": 3, "info": link}])
        active = payload(graph, set())
        assert active["text"] == expected, (source, active)
        if not expected:
            assert active == hidden
            continue
        assert active["tooltip"].endswith("&lt;Chat&gt;&amp;"), active
        update(graph, [{"id": 3, "info": link | {"state": "paused"}}])
        assert payload(graph, set()) == hidden
        update(graph, [{"id": 3, "info": link}])
        assert payload(graph, set()) == active
        update(graph, [{"id": 3, "info": None}])
        assert payload(graph, set()) == hidden

    # Confirmed mic + unconfirmed /dev/video open renders both distinct glyphs;
    # overlapping unconfirmed video sources deduplicate the bar icon.
    mic_graph = {
        1: {"state": "running", "props": {"media.class": "Audio/Source"}},
        2: {
            "state": "running",
            "props": {"media.class": "Stream/Input/Audio", "application.name": "Meet"},
        },
        3: {"state": "active", "output-node-id": 1, "input-node-id": 2},
    }
    combined = payload(mic_graph, {"firefox"})
    assert combined["text"] == f"{mic} {cam_unconfirmed}", combined
    assert "<b>Microphone:</b> Meet" in combined["tooltip"]
    assert (
        "<b>Video device open (capture unconfirmed):</b> firefox" in combined["tooltip"]
    )

    unknown_video_graph = {
        1: {"state": "running", "props": {}},
        2: {
            "state": "running",
            "props": {"media.class": "Stream/Input/Video", "application.name": "Obs"},
        },
        3: {"state": "active", "output-node-id": 1, "input-node-id": 2},
    }
    deduped = payload(unknown_video_graph, {"firefox"})
    assert deduped["text"] == cam_unconfirmed, deduped
    assert "<b>Video capture (unknown source):</b> Obs" in deduped["tooltip"]
    assert (
        "<b>Video device open (capture unconfirmed):</b> firefox" in deduped["tooltip"]
    )


check_privacy()
check_voxtype_ai()

# Native Wlogout layout is newline-separated objects, not a JSON array.
layout = [json.loads(line) for line in data["wlogout"].splitlines()]
assert (
    next(x for x in layout if x["label"] == "lock")["action"]
    == data["menus"][0]["wlogout"]
)
assert (
    data["waybarRender"][0]["custom/power"]["menu-actions"]["lock"]
    == data["menus"][0]["waybar"]
)
# Apply the native format generator's jq operation to its structured value.
rendered_waybar = subprocess.check_output(
    ["jq", ".value"], input=json.dumps({"value": data["waybarRender"]}), text=True
)
(scratch / "waybar.json").write_text(rendered_waybar)
session_home = Path(
    subprocess.check_output(
        [
            "nix",
            "build",
            "--no-link",
            "--print-out-paths",
            data["waybarSession"] + "^*",
        ],
        text=True,
    ).strip()
)
for desktop, wm, modes in (
    ("Hyprland:wlroots", "hyprland", ["hyprland/submap"]),
    ("GNOME:niri", "niri", []),
    ("sway", "sway", ["sway/mode"]),
    ("notniri", None, []),
):
    directory, level, value = subprocess.check_output(
        [session_home / "bin/waybar", "-l", "debug"],
        env={"XDG_CONFIG_HOME": str(session_home), "XDG_CURRENT_DESKTOP": desktop},
        text=True,
    ).splitlines()
    assert (level, value) == ("-l", "debug")
    assert Path(directory) == session_home / "waybar/sessions" / (wm or "other")
    bar = json.loads((Path(directory) / "config").read_text())[0]
    assert bar["modules-left"] == ([f"{wm}/window"] if wm else [])
    assert bar["modules-right"] == [*modes, "clock"]
    assert bar["group/control-center"]["modules"] == (
        ["custom/hyprsunset", "bluetooth"] if wm == "hyprland" else ["bluetooth"]
    )

for menu in data["menus"]:
    assert menu["wlogout"] == menu["waybar"]
    for desktop, name, index, argv in (
        ("sway", "swaylock", 0, ["-defF"]),
        ("niri", "swaylock", 0, ["-defF"]),
        ("GNOME:niri", "swaylock", 0, ["-defF"]),
        ("Hyprland", "hyprlock", 1, ["--immediate"]),
        ("Hyprland:wlroots", "hyprlock", 1, ["--immediate"]),
    ):
        result, calls = run(
            menu["wlogout"], {"XDG_CURRENT_DESKTOP": desktop}, check=False
        )
        if menu["bits"][index]:
            assert result.returncode == 0
            assert (
                len(calls) == 1
                and calls[0]["name"] == name
                and calls[0]["argv"] == argv
            )
        else:
            assert result.returncode == 1 and not calls
        _, calls = run(menu["ashell"], {"XDG_CURRENT_DESKTOP": desktop})
        if menu["bits"][index]:
            assert len(calls) == 1 and calls[0]["name"] == name and not calls[0]["argv"]
        else:
            assert len(calls) == 1 and calls[0]["name"] == "loginctl"
            assert calls[0]["argv"] == ["lock-session"]
    for desktop in ("", "GNOME", "notniri"):
        result, calls = run(
            menu["wlogout"], {"XDG_CURRENT_DESKTOP": desktop}, check=False
        )
        assert result.returncode == 1 and not calls
        _, calls = run(menu["ashell"], {"XDG_CURRENT_DESKTOP": desktop})
        assert len(calls) == 1 and calls[0]["name"] == "loginctl"
        assert calls[0]["argv"] == ["lock-session"]
    # Enablement, not executable closure presence: both stubs exist for every case.
    for index, name in enumerate(("swaylock", "hyprlock")):
        if not menu["bits"][index]:
            assert data["packages"][name] not in menu["wlogout"]
            assert data["packages"][name] not in menu["ashell"]

locker = Path(data["packages"]["swaylock"])
for flag, valid in (("--immediate", False), ("--grace", True)):
    argv = [str(locker), flag] + (["0"] if valid else []) + ["--help"]
    result = subprocess.run(argv, text=True, capture_output=True, check=False)
    # Help returns 1 in swaylock-effects; it exits before any Wayland/PAM setup.
    assert ("unrecognized option" not in result.stderr) == valid, result.stderr
if args.niri_bin:
    config = scratch / "niri.kdl"
    config.write_text(data["niri"]["kdl"])
    subprocess.run([str(args.niri_bin), "validate", "-c", str(config)], check=True)
if args.sway_bin:
    config = scratch / "sway.conf"
    config.write_text(data["sway"]["rendered"])
    sway_env = os.environ | {
        "WLR_BACKENDS": "headless",
        "WLR_RENDERER": "pixman",
        "XDG_RUNTIME_DIR": str(scratch),
    }
    subprocess.run(
        [str(args.sway_bin), "--validate", "-c", str(config)], env=sway_env, check=True
    )
if args.lua_bin:
    callback = data["hyprland"]["wallpaperCallback"]["expr"]
    subprocess.run(
        [str(args.lua_bin), "-"],
        input=f"local callback = {callback}\nlocal capture = {hypr_capture['s']}\n"
        + """
local commands = {}
local active
hl = {
  get_active_monitor = function() return active end,
  exec_cmd = function(command) table.insert(commands, command) end,
}
callback({ id = 1 })
assert(#commands == 0)
active = { name = "DP-1" }
callback({ id = 1 })
callback({ id = 1, monitor = { name = "DP-1" } })
callback({ id = 1, monitor = "DP-2" })
callback({ id = 2, monitor = "DP-2", special = true })
assert(#commands == 2)
assert(commands[1]:match("^hyprctl hyprpaper wallpaper DP%-1,"))
assert(commands[2]:match("^hyprctl hyprpaper wallpaper DP%-2,"))
capture()
assert(commands[3] == 'run-as-service desktop-capture screen copy "DP-1"')
active = nil
capture()
assert(commands[4] == 'run-as-service desktop-capture screen copy')
""",
        text=True,
        check=True,
    )

print(
    "PASS: native graphical renders, brightness, Sway workspace and command flow, Niri wallpaper service, SwayNC actions, recorder outputs, locker menu matrix and flag parsing"
)
