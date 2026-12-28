"""Preview temporary Wayland display profiles from the configured layout."""

import argparse
import json
import os
import re
import signal
import socket
import subprocess
import sys
import time

SECONDS = 15
ERRORS = (
    OSError,
    RuntimeError,
    ValueError,
    KeyError,
    TypeError,
    AttributeError,
    subprocess.TimeoutExpired,
)


def desktop():
    sockets = {
        "hyprland": "HYPRLAND_INSTANCE_SIGNATURE",
        "sway": "SWAYSOCK",
        "niri": "NIRI_SOCKET",
    }
    current = os.getenv("XDG_CURRENT_DESKTOP", "").lower()
    if current:
        matches = sockets.keys() & set(current.split(":"))
    else:
        matches = {name for name, key in sockets.items() if os.getenv(key)}
    if len(matches) != 1:
        raise RuntimeError("Run display-profiles in Hyprland, Sway or Niri.")
    return matches.pop()


def run(*args, timeout=5, cancel=()):
    result = subprocess.run(
        args, capture_output=True, text=True, timeout=timeout, check=False
    )
    if result.returncode in cancel:
        return None
    if result.returncode:
        raise RuntimeError(
            f"{args[0]}: {result.stderr or result.stdout or 'command failed'}"
        )
    return result.stdout.strip()


def dialog(*args, timeout=None):
    return run(
        "zenity", "--title=Display profiles", *args, timeout=timeout, cancel=(1, 5)
    )


def layout(mode, scale):
    return mode["width"], mode["height"], scale


def requested(wm, output, profile="default"):
    if wm == "hyprland" and profile != "presentation":
        return layout(output["mode"], output["hyprland"]["scale"])
    return layout(output["mode"], output["scale"])


def displays(wm):
    if wm == "hyprland":
        monitors = json.loads(run("hyprctl", "-j", "monitors", "all"))
        return {
            m["name"]: layout(m, m["scale"])
            if not m["disabled"] and m["dpmsStatus"]
            else None
            for m in monitors
        }
    if wm == "sway":
        monitors = json.loads(run("swaymsg", "-r", "-t", "get_outputs"))
        return {
            m["name"]: layout(m["current_mode"], m["scale"])
            if m["active"] and m["power"]
            else None
            for m in monitors
        }
    monitors = json.loads(run("niri", "msg", "--json", "outputs"))
    return {
        name: layout(m["modes"][m["current_mode"]], m["logical"]["scale"])
        if m["current_mode"] is not None and m["logical"]
        else None
        for name, m in monitors.items()
    }


def wait_for(wm, expected, *, allow_missing=False):
    # A successful command can precede the actual modeset, or select a fallback.
    deadline = time.monotonic() + 3
    while True:
        state = displays(wm)
        pending = [
            name
            for name, mode in expected.items()
            if (not allow_missing or name in state) and state.get(name) != mode
        ]
        if not pending:
            return state
        if time.monotonic() >= deadline:
            raise RuntimeError(
                f"{wm} did not apply the layout on {', '.join(pending)}."
            )
        time.sleep(0.1)


def configure(wm, output, profile="default"):
    name = output["name"]
    mode = output["mode"]
    resolution = f"{mode['width']}x{mode['height']}"
    if mode["refresh"] is None:
        timing = "preferred" if wm == "hyprland" else "auto"
    else:
        timing = f"{resolution}@{mode['refresh']}"
    settings = output["hyprland"] if wm == "hyprland" else output
    # Keep each connector's position so the displays never overlap during handoff.
    x, y = settings["position"]["x"], settings["position"]["y"]
    _, _, scale = requested(wm, output, profile)
    off = profile == "off"

    if wm == "hyprland":
        fields = "disabled=true"
        if not off:
            fields = (
                f'disabled=false, mode="{timing}", position="{x}x{y}", scale={scale}'
            )
            if settings["vrr"] is not None:
                fields += f", vrr={settings['vrr']}"
            if settings["bitdepth"] is not None:
                fields += f", bitdepth={settings['bitdepth']}"
        reply = run("hyprctl", "eval", f'hl.monitor({{output="{name}", {fields}}})')
        if reply != "ok":
            raise RuntimeError(f"Hyprland rejected {name}: {reply}")
    elif wm == "sway":
        action = (
            "disable"
            if off
            else f"enable power on mode {resolution} scale {scale} pos {x} {y}"
        )
        reply = json.loads(run("swaymsg", "-r", f"output {name} {action}"))
        if not reply or not all(item["success"] is True for item in reply):
            raise RuntimeError(f"Sway rejected {name}: {reply}")
    else:
        actions = (
            [("off",)]
            if off
            else [
                ("mode", timing),
                ("scale", str(scale)),
                ("position", "set", "--", str(x), str(y)),
                ("on",),
            ]
        )
        for action in actions:
            reply = json.loads(run("niri", "msg", "--json", "output", name, *action))
            # Niri queues changes on missing connectors. Finish the sequence
            # through "on" so a screen unplugged during preview comes back.
            if profile == "default" and reply == "OutputWasMissing":
                continue
            if reply != "Applied":
                raise RuntimeError(f"Niri could not configure {name}: {reply}")


def restore(wm, outputs):
    # Recover the other displays even if one connector disappeared or failed.
    failures = []
    for output in outputs:
        try:
            configure(wm, output)
        except ERRORS as error:
            failures.append(str(error))
    if failures:
        raise RuntimeError(
            "Could not fully restore the layout:\n" + "\n".join(failures)
        )
    wait_for(wm, {o["name"]: requested(wm, o) for o in outputs}, allow_missing=True)


def choose(outputs):
    wide = max(outputs, key=lambda o: o["mode"]["width"] / o["mode"]["height"])
    other = next(o for o in outputs if o != wide)
    mode, scale = other["mode"], other["scale"]
    size = f"{round(mode['width'] / scale)}x{round(mode['height'] / scale)}"
    labels = {
        "default": "Default: all connected displays in your layout",
        "ultrawide": f"Ultrawide: {wide['name']} only",
        "presentation": f"Presentation: {other['name']} only, {size} workspace (not mirrored)",
    }
    parser = argparse.ArgumentParser(
        prog="display-profiles",
        description="With no profile, open the chooser. Default (dual) restores the configured "
        f"layout. {labels['presentation']}. Confirm changes within {SECONDS} seconds "
        "or the default layout returns. No configuration files are changed.",
    )
    parser.add_argument(
        "--inline", action="store_true", help="Confirm a preset in a notification."
    )
    parser.add_argument("profile", nargs="?", choices=[*labels, "dual"])
    args = parser.parse_args(sys.argv[2:])
    profile = args.profile
    if args.inline and not profile:
        parser.error("--inline requires a profile")
    if not profile:
        profile = dialog(
            "--list",
            "--width=560",
            "--height=270",
            "--ok-label=Apply",
            "--column=Profile",
            "--hide-column=1",
            "--print-column=1",
            "--column=Layout",
            f"--text=Single-display changes revert after {SECONDS} seconds unless you keep them.",
            *(field for row in labels.items() for field in row),
        )
        if not profile:
            sys.exit(0)
    if profile in ("default", "dual"):
        return None
    target = wide if profile == "ultrawide" else other
    return profile, target, labels[profile], args.inline


def confirm(note, inline):
    question = f"Keep this change? The default layout returns in {SECONDS} seconds."
    if not inline:
        reply = dialog(
            "--question",
            "--no-markup",
            "--default-cancel",
            "--ok-label=Keep",
            "--cancel-label=Restore",
            f"--timeout={SECONDS}",
            f"--text={note}\n\n{question}",
            timeout=SECONDS + 1,
        )
        return reply is not None

    return (
        run(
            "confirm-notification",
            str(SECONDS),
            note,
            question,
            "Keep",
            "Restore",
            timeout=SECONDS + 2,
            cancel=(1,),
        )
        is not None
    )


def main():
    outputs = json.loads(sys.argv[1])
    # These names go into Lua and Sway commands, not just argv.
    if not all(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", o["name"]) for o in outputs):
        raise RuntimeError("Expected display connector names, such as DP-1.")
    selection = choose(outputs)
    wm = desktop()
    state = displays(wm)
    connected = [o for o in outputs if o["name"] in state]
    if not connected:
        raise RuntimeError("No configured displays are connected.")
    if selection is None:
        restore(wm, connected)
        return

    profile, target, note, inline = selection
    name = target["name"]
    if target not in connected:
        raise RuntimeError(f"{name} is not connected. No displays were changed.")
    desired = requested(wm, target, profile)
    keep = False
    try:
        configure(wm, target, profile)
        for output in connected:
            if output != target:
                state = wait_for(wm, {name: desired})
                if output["name"] in state:
                    configure(wm, output, "off")
        expected = {o["name"]: desired if o == target else None for o in connected}
        wait_for(wm, expected)
        if confirm(note, inline):
            wait_for(wm, expected)
            keep = True
    finally:
        if not keep:
            restore(wm, connected)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    signal.signal(signal.SIGHUP, signal.default_int_handler)
    try:
        # Serialize previews without writing a lock file or leaving a background process.
        with socket.socket(socket.AF_UNIX) as lock:
            try:
                lock.bind(f"\0display-profiles-{os.getuid()}")
            except OSError as error:
                raise RuntimeError(
                    "A display change is already in progress."
                ) from error
            main()
    except KeyboardInterrupt:
        sys.exit(130)
    except ERRORS as error:
        print(f"display-profiles: {error}", file=sys.stderr)
        try:
            if "--inline" in sys.argv:
                run("notify-send", "--urgency=critical", "Display profiles", str(error))
            elif len(sys.argv) == 2:
                dialog("--error", "--no-markup", f"--text={error}")
        except ERRORS as dialog_error:
            print(dialog_error, file=sys.stderr)
        sys.exit(1)
