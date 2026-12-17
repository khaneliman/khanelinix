"""Look up this desktop's declared shortcuts without running a selection."""

import json
import re
import runpy
import subprocess
import sys


def hyprland_action(expr):
    # The bind generator uses JSON strings for Lua command literals, including
    # the monitor-aware screenshot and recording callbacks. Never run the Lua.
    command = re.search(r'(?:exec_(?:cmd|raw)\(|local command = )(?=")', expr)
    if command:
        return json.JSONDecoder().raw_decode(expr, command.end())[0]
    directions = {"u": "up", "d": "down", "l": "left", "r": "right"}
    expr = re.sub(
        r'monitor = "([udlr])"', lambda m: f"monitor {directions[m[1]]}", expr
    )
    expr = expr.replace("follow = true", "and follow").replace(
        "follow = false", "silently"
    )
    return re.sub(r'hl\.(?:dsp\.|dispatch)|\b(?:function|end)\b|[.(){}"=,_]', " ", expr)


def actions(desktop, bindings):
    if desktop == "hyprland":
        for key, callback, *options in bindings:
            description = options and options[0].get("description")
            yield key, description or hyprland_action(callback["expr"])
    elif desktop == "niri":
        for key, bind in bindings.items():
            if title := bind.get("_props", {}).get("hotkey-overlay-title"):
                yield key, title
                continue
            for name, args in bind.items():
                if name.startswith("_"):
                    continue
                if isinstance(args, dict):
                    args = args.get("_args", []) + [
                        f"{k}={v}" for k, v in args.get("_props", {}).items()
                    ]
                if isinstance(args, list):
                    args = " ".join(map(str, args))
                action = "" if name == "spawn" else name.replace("-", " ")
                yield key, f"{action} {args}".strip()
    else:
        yield from bindings.items()


def describe(command):
    command = re.sub(r"/nix/store/[^/\s]+/bin/|/nix/store/[a-z0-9]+-", "", command)
    command = re.sub(
        r"^(?:exec |run-as-service |uwsm app .*? -- |(?:bash|sh) -l?c '?)+", "", command
    )
    command = " ".join(command.removesuffix(", mode default").split())
    if "cliphist list" in command:
        return "Clipboard history (cliphist)"
    if "Color Code:" in command:
        return "Color picker"
    if "swaymsg -t get_tree" in command or "hyprprop" in command:
        return "Inspect active window"
    if re.search(r"\b(grim|grimblast|hyprshot)\b", command):
        target = "screen"
        if re.search(r"slurp|region|area", command):
            target = "area"
        elif re.search(r"active|window", command):
            target = "window"
        if re.search(r"satty|swappy", command):
            return f"Annotate {target} screenshot"
        if re.search(r"wl-copy|clipboard-only|copy ", command):
            return f"Copy {target} screenshot to clipboard"
        return f"Save {target} screenshot"
    return {
        "kill": "Close window",
        "kitty": "Open terminal (kitty)",
        "firefox": "Open browser (firefox)",
        "nautilus": "Open file manager (nautilus)",
        "swaync-client -t -sw": "Toggle notification center",
        "vicinae open": "Open launcher (Vicinae)",
    }.get(command, command)


def rows(desktop, groups):
    shortcuts = {}
    triggers = {}
    for mode, bindings in groups.items():
        for key, command in actions(desktop, bindings):
            if not command or command in ("nop", "true"):
                continue
            key = key.replace(" + ", "+")
            label = describe(command)
            if not mode and label.startswith(("mode ", "submap ")):
                triggers[label.split(" ", 1)[1]] = key
            shortcuts.setdefault((mode, key), []).append(label)

    for (mode, key), labels in shortcuts.items():
        if mode in triggers:
            key = f"{triggers[mode]} then {key}"
        context = f"[{mode}] " if mode else ""
        yield f"{key}  |  {context}{'; '.join(labels)}"


def main():
    # Share window-actions' desktop detection and picker, not its dispatch.
    picker = runpy.run_path(sys.argv[1])
    desktop = picker["compositor"]().__name__
    with open(sys.argv[2]) as index:
        groups = json.load(index).get(desktop, {})
    picker["choose"](f"{desktop.title()} shortcuts", rows(desktop, groups))


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        sys.exit(f"desktop-shortcuts: {error}")
