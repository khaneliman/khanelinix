"""Pick a Wayland window in Vicinae without relying on keyboard focus."""

import json
import os
import re
import subprocess
import sys
from typing import NamedTuple


class Workspace(NamedTuple):
    output: str
    name: str


class Window(NamedTuple):
    key: int | str
    workspace: Workspace
    app: str | None
    title: str | None

    def __str__(self):
        return (
            f"{self.workspace.output} / {self.workspace.name} | "
            f"{self.app or 'Unknown'} | {self.title or 'Untitled'}"
        )


def query(*args):
    return json.loads(subprocess.check_output(args))


def workspace_name(space):
    number = str(space.get("idx", space.get("address", "")))
    name = space.get("name") or ""
    return name if name == number else f"{number} {name}".strip()


def sway():
    windows = []

    def visit(node, output="", workspace=""):
        if node["type"] == "output":
            output = node["name"]
        elif node["type"] == "workspace":
            workspace = node["name"]
        elif "app_id" in node or node.get("window") or node.get("window_properties"):
            properties = node.get("window_properties") or {}
            app = node.get("app_id") or properties.get("class")
            windows.append(
                Window(node["id"], Workspace(output, workspace), app, node.get("name"))
            )
        for child in node.get("nodes", []) + node.get("floating_nodes", []):
            visit(child, output, workspace)

    visit(query("swaymsg", "-t", "get_tree"))
    # A layer-shell launcher can hold focus instead of any node in get_tree.
    spaces = query("swaymsg", "-t", "get_workspaces")
    current = next(
        (Workspace(s["output"], s["name"]) for s in spaces if s["focused"]), None
    )
    return windows, {s["output"] for s in spaces}, current


def niri():
    spaces = {}
    current = None
    for s in query("niri", "msg", "--json", "workspaces"):
        spaces[s["id"]] = Workspace(s["output"], workspace_name(s))
        if s["is_focused"]:
            current = spaces[s["id"]]
    windows = [
        Window(w["id"], spaces[w["workspace_id"]], w.get("app_id"), w.get("title"))
        for w in query("niri", "msg", "--json", "windows")
        if w["workspace_id"] in spaces
    ]
    return windows, {s.output for s in spaces.values() if s.output}, current


def hyprland():
    outputs = {}
    current = None
    for m in query("hyprctl", "-j", "monitors"):
        outputs[m["id"]] = m["name"]
        if m["focused"]:
            name = workspace_name(m.get("specialWorkspace") or {}) or workspace_name(
                m["activeWorkspace"]
            )
            current = Workspace(m["name"], name)
    windows = [
        Window(
            w["stableId"],
            Workspace(outputs[w["monitor"]], workspace_name(w["workspace"])),
            w.get("class"),
            w.get("title"),
        )
        for w in query("hyprctl", "-j", "clients")
        if w["monitor"] in outputs and w.get("mapped", True)
    ]
    return windows, set(outputs.values()), current


def compositor():
    backends = {
        "sway": (sway, "SWAYSOCK"),
        "niri": (niri, "NIRI_SOCKET"),
        "hyprland": (hyprland, "HYPRLAND_INSTANCE_SIGNATURE"),
    }
    desktop = os.getenv("XDG_CURRENT_DESKTOP") or os.getenv("XDG_SESSION_DESKTOP")
    # Session services can retain stale socket variables from another desktop.
    if desktop:
        for name in desktop.lower().split(":"):
            if name in backends:
                return backends[name][0]
    else:
        active = [fn for fn, socket in backends.values() if os.getenv(socket)]
        if len(active) == 1:
            return active[0]
    sys.exit("No supported Wayland desktop found")


def choose(prompt, items):
    rows = {}
    for i, item in enumerate(items, 1):
        label = "".join(c if c.isprintable() else " " for c in str(item))
        rows[f"{i}. {label.strip()}"] = item
    if not rows:
        sys.exit(f"{prompt}: no matches")
    result = subprocess.run(
        ["vicinae", "dmenu", "--no-quick-look", "-p", prompt],
        input="\n".join(rows) + "\n",
        capture_output=True,
        text=True,
        check=False,
    )
    selected = result.stdout.removesuffix("\n")
    if not selected and not result.stderr and result.returncode in (0, 1):
        sys.exit(0)
    result.check_returncode()
    # Dmenu can also return arbitrary search text instead of a selected entry.
    if selected not in rows:
        sys.exit("Choose an entry from the list")
    return rows[selected]


def dispatch(backend, key, action, output):
    if action != "focus" and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", output):
        sys.exit("Invalid display name")
    if backend is hyprland:
        if not re.fullmatch(r"[0-9a-f]+", key):
            sys.exit("Invalid Hyprland window ID")
        selector = f"window = 'stableid:{key}'"
        command = f"hl.dsp.focus({{ {selector} }})"
        if action != "focus":
            target = (
                f"monitor = '{output}'"
                if action == "move"
                else "workspace = hl.get_active_special_workspace() or hl.get_active_workspace()"
            )
            command = f"hl.dsp.window.move({{ {selector}, {target}, follow = false }})"
        reply = subprocess.check_output(["hyprctl", "dispatch", command], text=True)
        if reply.strip() != "ok":
            sys.exit(f"Hyprland: {reply.strip()}")
    elif type(key) is not int or key <= 0:
        sys.exit("Invalid window ID")
    elif backend is sway:
        command = {
            "focus": "focus",
            "move": f"move container to output {output}",
            "rescue": "move container to workspace current",
        }[action]
        subprocess.check_output(["swaymsg", f"[con_id={key}] {command}"])
    else:
        # Niri targets the active workspace even on the window's own monitor.
        command = "focus-window" if action == "focus" else "move-window-to-monitor"
        args = ["niri", "msg", "action", command, "--id", str(key)]
        subprocess.check_output(args + ([output] if output else []))


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "focus"
    if len(sys.argv) > 2 or action not in ("focus", "move", "rescue"):
        sys.exit("Usage: window-actions [move|rescue]")
    backend = compositor()
    windows, outputs, current = backend()
    if action == "move" and len(outputs) < 2:
        sys.exit("No other connected display")
    if action == "rescue":
        windows = [w for w in windows if w.workspace != current]
    window = choose(f"{action.title()} window", windows)
    output = None
    if action == "move":
        output = choose("Send to display", sorted(outputs - {window.workspace.output}))

    windows, outputs, current = backend()
    if not any(w.key == window.key for w in windows):
        sys.exit("The selected window is no longer open")
    if action == "rescue":
        if not current:
            sys.exit("No focused workspace")
        output = current.output
    if action != "focus" and output not in outputs:
        sys.exit("The selected display is no longer connected")
    dispatch(backend, window.key, action, output)


if __name__ == "__main__":
    try:
        main()
    except (
        OSError,
        subprocess.CalledProcessError,
        ValueError,
        KeyError,
        TypeError,
    ) as error:
        sys.exit(f"window-actions: {error}")
