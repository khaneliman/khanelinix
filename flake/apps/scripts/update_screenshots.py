#!/usr/bin/env python3
"""Stage clean desktop workspaces, capture screenshots, and update README.md."""

from __future__ import annotations

import argparse
import contextlib
import copy
import json
import os
import platform
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any


@dataclass(frozen=True)
class ShotSpec:
    name: str
    filename_stem: str
    title: str
    alt: str
    description: str


LINUX_SHOTS: dict[str, ShotSpec] = {
    "desktop": ShotSpec(
        name="desktop",
        filename_stem="nixos-desktop",
        title="Hyprland Desktop",
        alt="NixOS Hyprland desktop with Waybar, Neovim, Yazi, and Fastfetch",
        description="Waybar, Neovim (flake.nix), Yazi, and Fastfetch on a 2560x1440 workspace",
    ),
    "control-center": ShotSpec(
        name="control-center",
        filename_stem="nixos-control-center",
        title="SwayNC Control Center",
        alt="NixOS SwayNC control center and Waybar",
        description="Isolated SwayNC control center with demo notifications and toggles",
    ),
    "launcher": ShotSpec(
        name="launcher",
        filename_stem="nixos-launcher",
        title="Vicinae Launcher",
        alt="NixOS desktop with Vicinae launcher",
        description="Vicinae launcher overlay over the TokyoNight desktop",
    ),
}

MACOS_SHOTS: dict[str, ShotSpec] = {
    "desktop": ShotSpec(
        name="desktop",
        filename_stem="macos-desktop",
        title="macOS Desktop",
        alt="macOS desktop with SketchyBar, Neovim, Yazi, and Fastfetch",
        description="SketchyBar with tiled Neovim, Yazi, and Fastfetch terminals",
    ),
    "bar": ShotSpec(
        name="bar",
        filename_stem="macos-bar",
        title="SketchyBar Control Center",
        alt="macOS desktop with SketchyBar control center popup open",
        description="SketchyBar with a control center popover expanded",
    ),
}

DEFAULT_LINUX_SHOTS = ("desktop", "control-center", "launcher")
DEFAULT_MACOS_SHOTS = ("desktop", "bar")

NVIM_SHOWCASE_CMD = [
    "nvim",
    "-n",
    "-c",
    (
        "lua vim.notify = function() end; "
        "local function clear() pcall(function() require('snacks').notifier.hide() end) end; "
        "vim.defer_fn(clear, 3500); vim.defer_fn(clear, 6000)"
    ),
    "flake.nix",
]


def find_repo_root(start: Path | None = None) -> Path:
    cwd = (start or Path.cwd()).resolve()
    for candidate in (cwd, *cwd.parents):
        if (candidate / "flake.nix").is_file() and (candidate / "README.md").is_file():
            return candidate
    env_flake = os.environ.get("NH_FLAKE") or os.environ.get("FLAKE")
    if env_flake:
        candidate = Path(env_flake).expanduser().resolve()
        if (candidate / "flake.nix").is_file():
            return candidate
    raise RuntimeError(
        "Could not locate khanelinix repository root. Pass --root /path/to/khanelinix."
    )


def detect_platform(override: str | None = None) -> str:
    if override:
        return override
    system = platform.system().lower()
    if system == "linux":
        return "linux"
    if system == "darwin":
        return "macos"
    raise RuntimeError(f"Unsupported platform: {system}")


def parse_mode(mode: str) -> tuple[int, int, int]:
    match = re.fullmatch(r"(\d+)x(\d+)(?:@(\d+))?", mode.strip())
    if not match:
        raise ValueError(
            f"Invalid --mode {mode!r}; expected WIDTHxHEIGHT or WIDTHxHEIGHT@HZ."
        )
    width = int(match.group(1))
    height = int(match.group(2))
    refresh = int(match.group(3) or 60)
    return width, height, refresh


def compute_headless_position(monitors: list[dict[str, Any]], gap: int = 640) -> str:
    max_right = 0
    for mon in monitors:
        scale = float(mon.get("scale") or 1.0)
        logical_w = round(float(mon.get("width", 0)) / scale)
        right = int(mon.get("x", 0)) + logical_w
        max_right = max(max_right, right)
    return f"{max_right + gap}x0"


def run_cmd(
    argv: list[str],
    *,
    env: dict[str, str] | None = None,
    timeout: float = 15,
    check: bool = True,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        argv,
        env=env,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=check,
    )


def discover_hyprland_env(base_env: dict[str, str] | None = None) -> dict[str, str]:
    env = dict(os.environ if base_env is None else base_env)
    runtime_dir = Path(env.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        hypr_dir = runtime_dir / "hypr"
        if hypr_dir.is_dir():
            candidates = sorted(
                (
                    p
                    for p in hypr_dir.iterdir()
                    if p.is_dir() and (p / ".socket.sock").exists()
                ),
                key=lambda p: p.stat().st_mtime,
                reverse=True,
            )
            if candidates:
                env["HYPRLAND_INSTANCE_SIGNATURE"] = candidates[0].name
    if not env.get("WAYLAND_DISPLAY"):
        sockets = sorted(runtime_dir.glob("wayland-*"))
        sockets = [s for s in sockets if not s.name.endswith(".lock")]
        if sockets:
            env["WAYLAND_DISPLAY"] = sockets[0].name
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise RuntimeError(
            "HYPRLAND_INSTANCE_SIGNATURE not found. Run inside an active Hyprland session."
        )
    return env


def hyprctl_json(args: list[str], env: dict[str, str]) -> Any:
    res = run_cmd(["hyprctl", "-j", *args], env=env)
    return json.loads(res.stdout)


def hyprctl_eval(lua_expr: str, env: dict[str, str]) -> str:
    res = run_cmd(["hyprctl", "eval", lua_expr], env=env)
    reply = res.stdout.strip()
    if reply and reply != "ok":
        raise RuntimeError(f"hyprctl eval failed for {lua_expr!r}: {reply}")
    return reply


def lua_quote(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def resolve_hyprpaper_wallpaper(
    env: dict[str, str], explicit: str | None = None
) -> str | None:
    if explicit:
        path = Path(explicit).expanduser().resolve()
        if not path.is_file():
            raise RuntimeError(f"Wallpaper file not found: {path}")
        return str(path)

    active = run_cmd(["hyprctl", "hyprpaper", "listactive"], env=env, check=False)
    if active.returncode == 0 and active.stdout.strip():
        mapping: dict[str, str] = {}
        for line in active.stdout.splitlines():
            if ":" in line:
                mon, wp = line.split(":", 1)
                wp = wp.strip()
                if wp and Path(wp).is_file():
                    mapping[mon.strip()] = wp
        for preferred in ("DP-1", "DP-3"):
            if preferred in mapping:
                return mapping[preferred]
        if mapping:
            return next(iter(mapping.values()))

    conf = Path.home() / ".config/hypr/hyprpaper.conf"
    if conf.is_file():
        for line in conf.read_text(encoding="utf-8", errors="replace").splitlines():
            stripped = line.strip()
            if stripped.startswith("path="):
                candidate = stripped.split("=", 1)[1].strip()
                if Path(candidate).is_file():
                    return candidate
    return None


def build_headless_waybar_config(
    source_config: Any,
    *,
    output_name: str,
    workspace_id: str,
    sanitize: bool,
    demo_dbus_address: str | None,
) -> list[dict[str, Any]]:
    bars = source_config if isinstance(source_config, list) else [source_config]
    selected = None
    for bar in bars:
        if not isinstance(bar, dict):
            continue
        if bar.get("output") == "DP-1" or "group/stats" in (
            bar.get("modules-right") or []
        ):
            selected = bar
            break
    if selected is None:
        selected = next((b for b in bars if isinstance(b, dict)), None)
    if selected is None:
        raise RuntimeError("Waybar config contains no bar objects.")

    bar = copy.deepcopy(selected)
    bar["output"] = output_name

    ws_mod = bar.get("hyprland/workspaces")
    if isinstance(ws_mod, dict):
        ws_mod["all-outputs"] = False
        icons = dict(ws_mod.get("format-icons") or {})
        icons[str(workspace_id)] = icons.get("1", "󰎤")
        ws_mod["format-icons"] = icons
        rewrites = dict(ws_mod.get("window-rewrite") or {})
        rewrites.update(
            {
                "class<khanelinix-showcase-nvim>": "",
                "class<khanelinix-showcase-yazi>": "󰉋",
                "class<khanelinix-showcase-fetch>": "",
            }
        )
        ws_mod["window-rewrite"] = rewrites
        ws_mod["window-rewrite-group-threshold"] = max(
            int(ws_mod.get("window-rewrite-group-threshold") or 3), 4
        )

    if sanitize:
        codex_mod = bar.get("custom/codexbar")
        if isinstance(codex_mod, dict):
            codex_mod["exec"] = (
                """printf '%s\\n' '{"text":"󰚩 42%","tooltip":"CodexBar demo","class":"ok","percentage":42}'"""
            )
            codex_mod["interval"] = 3600

        gh_mod = bar.get("custom/github")
        if isinstance(gh_mod, dict):
            gh_mod["exec"] = (
                """printf '%s\\n' '{"text":"3","tooltip":"3 notifications","class":"has-notifications"}'"""
            )
            gh_mod["interval"] = 3600

        priv_mod = bar.get("custom/privacy")
        if isinstance(priv_mod, dict):
            priv_mod["exec"] = """printf '%s\\n' '{"text":"","tooltip":""}'"""
            priv_mod.pop("restart-interval", None)
            priv_mod["interval"] = 3600

    if demo_dbus_address:
        notif_mod = bar.get("custom/notification")
        if isinstance(notif_mod, dict) and isinstance(notif_mod.get("exec"), str):
            quoted = sh_quote(demo_dbus_address)
            notif_mod["exec"] = f"DBUS_SESSION_BUS_ADDRESS={quoted} {notif_mod['exec']}"

    return [bar]


def sh_quote(value: str) -> str:
    return "'" + value.replace("'", "'\"'\"'") + "'"


def terminal_argv(
    terminal: str,
    *,
    window_class: str,
    title: str,
    cwd: Path,
    command: list[str],
    macos: bool = False,
) -> list[str]:
    if terminal == "kitty":
        args = ["kitty"]
        if not macos:
            args.extend(["--class", window_class])
        args.extend(["--title", title, "-d", str(cwd), *command])
        return args
    if terminal == "ghostty":
        args = ["ghostty"]
        if not macos:
            args.append(f"--class={window_class}")
        args.extend(
            [
                f"--title={title}",
                f"--working-directory={cwd}",
                "-e",
                *command,
            ]
        )
        return args
    raise ValueError(f"Unsupported terminal: {terminal}")


def optimize_image(src_png: Path, dst: Path, image_format: str) -> Path:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if image_format == "webp":
        cwebp = shutil.which("cwebp")
        if not cwebp:
            raise RuntimeError(
                "cwebp not found on PATH; install libwebp or pass --format png."
            )
        run_cmd(
            [cwebp, "-quiet", "-q", "92", "-m", "6", str(src_png), "-o", str(dst)],
            timeout=30,
        )
        return dst
    if image_format == "png":
        shutil.copy2(src_png, dst)
        oxipng = shutil.which("oxipng")
        if oxipng:
            run_cmd([oxipng, "-q", "-o", "4", "--strip", "safe", str(dst)], timeout=60)
        return dst
    raise ValueError(f"Unsupported format: {image_format}")


def start_demo_dbus(env: dict[str, str]) -> tuple[subprocess.Popen[str], str]:
    proc = subprocess.Popen(
        ["dbus-daemon", "--session", "--nofork", "--print-address=1"],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    assert proc.stdout is not None
    address = proc.stdout.readline().strip()
    if not address:
        proc.terminate()
        raise RuntimeError("Failed to start isolated demo dbus-daemon.")
    return proc, address


def start_demo_swaync(
    env: dict[str, str], demo_dbus: str, monitor_name: str
) -> tuple[subprocess.Popen[str], dict[str, str]]:
    demo_env = dict(env)
    demo_env["DBUS_SESSION_BUS_ADDRESS"] = demo_dbus
    proc = subprocess.Popen(
        ["swaync"],
        env=demo_env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    deadline = time.monotonic() + 8.0
    while time.monotonic() < deadline:
        probe = run_cmd(["swaync-client", "-sw", "-c"], env=demo_env, check=False)
        if probe.returncode == 0:
            break
        time.sleep(0.15)
    else:
        proc.terminate()
        raise RuntimeError("Isolated demo swaync did not become ready in time.")

    run_cmd(
        ["swaync-client", "-sw", "--change-cc-monitor", monitor_name],
        env=demo_env,
        check=False,
    )
    run_cmd(
        ["swaync-client", "-sw", "--change-noti-monitor", monitor_name],
        env=demo_env,
        check=False,
    )
    if shutil.which("notify-send"):
        run_cmd(
            [
                "notify-send",
                "-a",
                "NixOS",
                "Generation activated",
                "khanelinix TokyoNight desktop ready",
            ],
            env=demo_env,
            check=False,
        )
        run_cmd(
            [
                "notify-send",
                "-a",
                "Tailscale",
                "Tailnet connected",
                "Fleet routes healthy across peers",
            ],
            env=demo_env,
            check=False,
        )
        time.sleep(0.25)
        run_cmd(["swaync-client", "-sw", "--hide-all"], env=demo_env, check=False)
    return proc, demo_env


def wait_for_layer(
    env: dict[str, str],
    monitor_name: str,
    namespace_substring: str,
    *,
    timeout: float = 6.0,
) -> bool:
    deadline = time.monotonic() + timeout
    needle = namespace_substring.lower()
    while time.monotonic() < deadline:
        layers = hyprctl_json(["layers"], env)
        mon_layers = layers.get(monitor_name, {}).get("levels", {})
        for entries in mon_layers.values():
            for entry in entries:
                ns = str(entry.get("namespace", "")).lower()
                if needle in ns:
                    return True
        time.sleep(0.15)
    return False


def wait_for_client(
    env: dict[str, str],
    window_class: str,
    *,
    timeout: float = 8.0,
) -> dict[str, Any]:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        for client in hyprctl_json(["clients"], env):
            if client.get("class") == window_class:
                return client
        time.sleep(0.15)
    raise RuntimeError(f"Timed out waiting for window class {window_class!r}.")


def capture_linux_shots(
    repo_root: Path,
    shots: list[ShotSpec],
    *,
    mode: str,
    scale: float,
    terminal: str,
    wallpaper: str | None,
    waybar_config_path: Path,
    waybar_style_path: Path,
    launcher_query: str,
    output_dir: Path,
    image_format: str,
    sanitize: bool,
    keep_stage: bool,
    settle_secs: float,
) -> list[tuple[ShotSpec, Path]]:
    width, height, refresh = parse_mode(mode)
    env = discover_hyprland_env()

    monitors_before = hyprctl_json(["monitors"], env)
    prev_focused = next((m for m in monitors_before if m.get("focused")), None)
    prev_monitor = prev_focused["name"] if prev_focused else None
    prev_workspace = (
        str(prev_focused["activeWorkspace"]["name"])
        if prev_focused and prev_focused.get("activeWorkspace")
        else None
    )

    before_names = {m["name"] for m in monitors_before}
    position = compute_headless_position(monitors_before)
    resolved_wallpaper = resolve_hyprpaper_wallpaper(env, wallpaper)

    headless_name: str | None = None
    procs: list[subprocess.Popen[Any]] = []
    vicinae_opened = False
    captured: list[tuple[ShotSpec, Path]] = []

    with tempfile.TemporaryDirectory(prefix="khanelinix-screenshots-") as tmp:
        tmp_dir = Path(tmp)
        try:
            run_cmd(["hyprctl", "output", "create", "headless"], env=env)
            deadline = time.monotonic() + 5.0
            while time.monotonic() < deadline:
                current = hyprctl_json(["monitors"], env)
                added = [m for m in current if m["name"] not in before_names]
                if added:
                    headless_name = added[0]["name"]
                    break
                time.sleep(0.1)
            if not headless_name:
                raise RuntimeError("Hyprland did not create a headless monitor.")

            timing = f"{width}x{height}@{refresh}"
            hyprctl_eval(
                f"hl.monitor({{output={lua_quote(headless_name)}, disabled=false, "
                f"mode={lua_quote(timing)}, position={lua_quote(position)}, scale={scale}}})",
                env,
            )

            headless_ws = ""
            deadline = time.monotonic() + 5.0
            while time.monotonic() < deadline:
                mons = hyprctl_json(["monitors"], env)
                match = next((m for m in mons if m["name"] == headless_name), None)
                if (
                    match
                    and match.get("width") == width
                    and match.get("height") == height
                ):
                    headless_ws = str(match["activeWorkspace"]["name"])
                    break
                time.sleep(0.1)
            if not headless_ws:
                raise RuntimeError(
                    f"Headless monitor {headless_name} did not reach {width}x{height}."
                )

            if resolved_wallpaper:
                run_cmd(
                    [
                        "hyprctl",
                        "hyprpaper",
                        "wallpaper",
                        f"{headless_name},{resolved_wallpaper},cover",
                    ],
                    env=env,
                    check=False,
                )

            demo_dbus_addr: str | None = None
            demo_swaync_env: dict[str, str] | None = None
            if (
                (sanitize or any(s.name == "control-center" for s in shots))
                and shutil.which("dbus-daemon")
                and shutil.which("swaync")
            ):
                dbus_proc, demo_dbus_addr = start_demo_dbus(env)
                procs.append(dbus_proc)
                swaync_proc, demo_swaync_env = start_demo_swaync(
                    env, demo_dbus_addr, headless_name
                )
                procs.append(swaync_proc)

            if waybar_config_path.is_file() and waybar_style_path.is_file():
                raw_cfg = json.loads(waybar_config_path.read_text(encoding="utf-8"))
                headless_wb_cfg = build_headless_waybar_config(
                    raw_cfg,
                    output_name=headless_name,
                    workspace_id=headless_ws,
                    sanitize=sanitize,
                    demo_dbus_address=demo_dbus_addr,
                )
                wb_cfg_file = tmp_dir / "waybar-config.json"
                wb_cfg_file.write_text(json.dumps(headless_wb_cfg), encoding="utf-8")
                wb_proc = subprocess.Popen(
                    ["waybar", "-c", str(wb_cfg_file), "-s", str(waybar_style_path)],
                    env=env,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                procs.append(wb_proc)
                wait_for_layer(env, headless_name, "waybar", timeout=6.0)

            # Focus the headless monitor while staging windows so every terminal lands there.
            hyprctl_eval(
                f"hl.dispatch(hl.dsp.focus({{monitor={lua_quote(headless_name)}}}))",
                env,
            )

            shell_bin = shutil.which("zsh") or shutil.which("sh") or "sh"
            term_env = {k: v for k, v in env.items() if not k.startswith("DIRENV_")}
            term_env["DIRENV_LOG_FORMAT"] = ""

            panes = [
                (
                    "khanelinix-showcase-nvim",
                    "nvim flake.nix",
                    NVIM_SHOWCASE_CMD,
                ),
                (
                    "khanelinix-showcase-yazi",
                    "yazi",
                    ["yazi", str(repo_root / "flake.nix")],
                ),
                (
                    "khanelinix-showcase-fetch",
                    "fastfetch",
                    [shell_bin, "-c", "clear && fastfetch && exec sleep 600"],
                ),
            ]
            nvim_address: str | None = None
            for idx, (win_class, title, cmd) in enumerate(panes):
                argv = terminal_argv(
                    terminal,
                    window_class=win_class,
                    title=title,
                    cwd=repo_root,
                    command=cmd,
                )
                proc = subprocess.Popen(
                    argv,
                    env=term_env,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
                procs.append(proc)
                client = wait_for_client(env, win_class, timeout=10.0)
                if idx == 0:
                    nvim_address = client["address"]
                if str(client.get("workspace", {}).get("name")) != headless_ws:
                    hyprctl_eval(
                        "hl.dispatch(hl.dsp.window.move({"
                        f"workspace={lua_quote(headless_ws)}, follow=false, "
                        f"window={lua_quote('address:' + client['address'])}}}))",
                        env,
                    )
                # Keep pane 2 focused before spawning pane 3 so dwindle splits the right column.
                if idx == 1:
                    hyprctl_eval(
                        "hl.dispatch(hl.dsp.focus({"
                        f"window={lua_quote('address:' + client['address'])}}}))",
                        env,
                    )
                time.sleep(0.25)

            time.sleep(0.5)
            if nvim_address:
                hyprctl_eval(
                    "hl.dispatch(hl.dsp.focus({"
                    f"window={lua_quote('address:' + nvim_address)}}}))",
                    env,
                )

            time.sleep(settle_secs)

            def park_cursor() -> None:
                if prev_monitor:
                    with contextlib.suppress(
                        OSError, RuntimeError, subprocess.SubprocessError
                    ):
                        hyprctl_eval(
                            f"hl.dispatch(hl.dsp.focus({{monitor={lua_quote(prev_monitor)}}}))",
                            env,
                        )

            def grab(spec: ShotSpec, *, move_cursor_off: bool = True) -> None:
                if move_cursor_off:
                    park_cursor()
                    time.sleep(0.15)
                raw_png = tmp_dir / f"{spec.filename_stem}.png"
                run_cmd(["grim", "-o", headless_name, str(raw_png)], env=env)
                dest = output_dir / f"{spec.filename_stem}.{image_format}"
                optimize_image(raw_png, dest, image_format)
                captured.append((spec, dest))
                size_kb = dest.stat().st_size // 1024
                print(f"Captured {spec.name} -> {dest} ({size_kb} KB)")

            for spec in shots:
                if spec.name == "desktop":
                    grab(spec)
                elif spec.name == "control-center":
                    if not demo_swaync_env:
                        raise RuntimeError(
                            "control-center shot requires dbus-daemon and swaync."
                        )
                    run_cmd(["swaync-client", "-sw", "-op"], env=demo_swaync_env)
                    wait_for_layer(env, headless_name, "swaync", timeout=4.0)
                    time.sleep(0.45)
                    grab(spec)
                    run_cmd(
                        ["swaync-client", "-sw", "-cp"],
                        env=demo_swaync_env,
                        check=False,
                    )
                    time.sleep(0.25)
                elif spec.name == "launcher":
                    if not shutil.which("vicinae"):
                        raise RuntimeError("vicinae not found on PATH.")
                    hyprctl_eval(
                        f"hl.dispatch(hl.dsp.focus({{monitor={lua_quote(headless_name)}}}))",
                        env,
                    )
                    open_cmd = ["vicinae", "open"]
                    if launcher_query:
                        open_cmd.extend(["-q", launcher_query])
                    run_cmd(open_cmd, env=env)
                    vicinae_opened = True
                    wait_for_layer(env, headless_name, "vicinae", timeout=4.0)
                    time.sleep(0.55)
                    grab(spec, move_cursor_off=False)
                    run_cmd(["vicinae", "close"], env=env, check=False)
                    vicinae_opened = False
                    time.sleep(0.25)

            if keep_stage:
                input("Stage kept open (--keep-stage). Press Enter to clean up...")
        finally:
            if vicinae_opened:
                run_cmd(["vicinae", "close"], env=env, check=False)
            for proc in reversed(procs):
                terminate_proc(proc)
            if prev_monitor:
                with contextlib.suppress(
                    OSError, RuntimeError, subprocess.SubprocessError
                ):
                    hyprctl_eval(
                        f"hl.dispatch(hl.dsp.focus({{monitor={lua_quote(prev_monitor)}}}))",
                        env,
                    )
                    if prev_workspace:
                        hyprctl_eval(
                            f"hl.dispatch(hl.dsp.focus({{workspace={lua_quote(prev_workspace)}}}))",
                            env,
                        )
            if headless_name:
                run_cmd(
                    ["hyprctl", "output", "remove", headless_name], env=env, check=False
                )

    return captured


def terminate_proc(proc: subprocess.Popen[Any]) -> None:
    if proc.poll() is not None:
        return
    try:
        proc.terminate()
        proc.wait(timeout=3)
    except (OSError, subprocess.SubprocessError):
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            proc.kill()
            proc.wait(timeout=2)


def detect_macos_wm() -> str:
    if shutil.which("yabai"):
        probe = run_cmd(["yabai", "-m", "query", "--spaces"], check=False)
        if probe.returncode == 0:
            return "yabai"
    if shutil.which("aerospace"):
        probe = run_cmd(["aerospace", "list-workspaces", "--focused"], check=False)
        if probe.returncode == 0:
            return "aerospace"
    return "none"


def capture_macos_shots(
    repo_root: Path,
    shots: list[ShotSpec],
    *,
    terminal: str,
    display_index: int,
    popup_item: str,
    output_dir: Path,
    image_format: str,
    keep_stage: bool,
    settle_secs: float,
) -> list[tuple[ShotSpec, Path]]:
    wm = detect_macos_wm()
    prev_space: str | None = None
    created_yabai_space: int | None = None
    procs: list[subprocess.Popen[Any]] = []
    popup_opened = False
    captured: list[tuple[ShotSpec, Path]] = []

    with tempfile.TemporaryDirectory(prefix="khanelinix-screenshots-") as tmp:
        tmp_dir = Path(tmp)
        try:
            if wm == "yabai":
                spaces = json.loads(
                    run_cmd(["yabai", "-m", "query", "--spaces"]).stdout
                )
                focused = next((s for s in spaces if s.get("has-focus")), None)
                if focused:
                    prev_space = str(focused["index"])
                run_cmd(["yabai", "-m", "space", "--create"])
                updated = json.loads(
                    run_cmd(["yabai", "-m", "query", "--spaces"]).stdout
                )
                target = max(updated, key=lambda s: s["index"])
                created_yabai_space = int(target["index"])
                run_cmd(["yabai", "-m", "space", "--focus", str(created_yabai_space)])
                time.sleep(0.4)
            elif wm == "aerospace":
                prev_space = run_cmd(
                    ["aerospace", "list-workspaces", "--focused"]
                ).stdout.strip()
                run_cmd(["aerospace", "workspace", "showcase"])
                time.sleep(0.3)

            shell_bin = shutil.which("zsh") or shutil.which("sh") or "sh"
            panes = [
                ("nvim flake.nix", NVIM_SHOWCASE_CMD),
                ("yazi", ["yazi", str(repo_root / "flake.nix")]),
                (
                    "fastfetch",
                    [shell_bin, "-c", "clear && fastfetch && exec sleep 600"],
                ),
            ]
            for title, cmd in panes:
                argv = terminal_argv(
                    terminal,
                    window_class="khanelinix-showcase",
                    title=title,
                    cwd=repo_root,
                    command=cmd,
                    macos=True,
                )
                procs.append(
                    subprocess.Popen(
                        argv,
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )
                )
                time.sleep(0.4)

            time.sleep(settle_secs)

            def grab(spec: ShotSpec) -> None:
                raw_png = tmp_dir / f"{spec.filename_stem}.png"
                run_cmd(
                    [
                        "/usr/sbin/screencapture",
                        "-x",
                        "-D",
                        str(display_index),
                        str(raw_png),
                    ]
                )
                dest = output_dir / f"{spec.filename_stem}.{image_format}"
                optimize_image(raw_png, dest, image_format)
                captured.append((spec, dest))
                size_kb = dest.stat().st_size // 1024
                print(f"Captured {spec.name} -> {dest} ({size_kb} KB)")

            for spec in shots:
                if spec.name == "desktop":
                    grab(spec)
                elif spec.name == "bar":
                    if not shutil.which("sketchybar"):
                        raise RuntimeError("sketchybar not found on PATH.")
                    run_cmd(["sketchybar", "--set", popup_item, "popup.drawing=on"])
                    popup_opened = True
                    time.sleep(0.5)
                    grab(spec)
                    run_cmd(
                        ["sketchybar", "--set", popup_item, "popup.drawing=off"],
                        check=False,
                    )
                    popup_opened = False

            if keep_stage:
                input("Stage kept open (--keep-stage). Press Enter to clean up...")
        finally:
            if popup_opened and shutil.which("sketchybar"):
                run_cmd(
                    ["sketchybar", "--set", popup_item, "popup.drawing=off"],
                    check=False,
                )
            for proc in reversed(procs):
                terminate_proc(proc)
            time.sleep(0.3)
            if wm == "yabai":
                if prev_space:
                    run_cmd(
                        ["yabai", "-m", "space", "--focus", prev_space], check=False
                    )
                if created_yabai_space is not None:
                    run_cmd(
                        ["yabai", "-m", "space", "--destroy", str(created_yabai_space)],
                        check=False,
                    )
            elif wm == "aerospace" and prev_space:
                run_cmd(["aerospace", "workspace", prev_space], check=False)

    return captured


def render_gallery_markdown(
    entries: list[tuple[ShotSpec, str]],
) -> str:
    if not entries:
        return ""
    hero_spec, hero_rel = entries[0]
    lines = [f"![{hero_spec.alt}]({hero_rel})"]
    rest = entries[1:]
    if rest:
        lines.append("")
        if len(rest) == 1:
            spec, rel = rest[0]
            lines.append(f"![{spec.alt}]({rel})")
        else:
            columns = 3 if len(rest) == 3 else 2
            lines.append("<table>")
            for idx in range(0, len(rest), columns):
                row = rest[idx : idx + columns]
                lines.append("  <tr>")
                for spec, rel in row:
                    colspan = f' colspan="{columns}"' if len(row) == 1 else ""
                    lines.append(
                        f'    <td align="center"{colspan}><img alt="{spec.alt}" src="{rel}" /><br/><sub>{spec.title}</sub></td>'
                    )
                lines.append("  </tr>")
            lines.append("</table>")
    return "\n".join(lines)


def update_readme_section(
    readme_text: str,
    platform_key: str,
    entries: list[tuple[ShotSpec, str]],
) -> str:
    start_marker = f"<!-- screenshots:{platform_key}:start -->"
    end_marker = f"<!-- screenshots:{platform_key}:end -->"
    body = render_gallery_markdown(entries)
    block = f"{start_marker}\n\n{body}\n{end_marker}"

    pattern = re.compile(
        re.escape(start_marker) + r".*?" + re.escape(end_marker),
        flags=re.DOTALL,
    )
    if pattern.search(readme_text):
        return pattern.sub(lambda _: block, readme_text, count=1)

    heading = "### NixOS" if platform_key == "nixos" else "### macOS"
    section_re = re.compile(
        r"(^" + re.escape(heading) + r")\s*\n(.*?)(?=^#{2,3}\s|\Z)",
        flags=re.MULTILINE | re.DOTALL,
    )
    match = section_re.search(readme_text)
    if not match:
        raise RuntimeError(f"Could not find '{heading}' heading in README.md.")

    replacement = f"{match.group(1)}\n\n{block}\n\n"
    return readme_text[: match.start()] + replacement + readme_text[match.end() :]


def select_shots(plat: str, raw_shots: str | None) -> list[ShotSpec]:
    catalog = LINUX_SHOTS if plat == "linux" else MACOS_SHOTS
    defaults = DEFAULT_LINUX_SHOTS if plat == "linux" else DEFAULT_MACOS_SHOTS
    names = (
        [item.strip() for item in raw_shots.split(",") if item.strip()]
        if raw_shots
        else list(defaults)
    )
    unknown = [name for name in names if name not in catalog]
    if unknown:
        raise ValueError(
            f"Unknown {plat} shot(s): {', '.join(unknown)}. "
            f"Available: {', '.join(catalog)}"
        )
    return [catalog[name] for name in names]


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="update-screenshots",
        description="Stage clean desktop workspaces, capture screenshots, and update README.md.",
    )
    parser.add_argument(
        "--root", type=Path, help="Repository root (default: auto-detect)."
    )
    parser.add_argument(
        "--platform",
        choices=("linux", "macos"),
        help="Target platform (default: auto-detect).",
    )
    parser.add_argument(
        "--shots",
        help="Comma-separated shot names (run --list to inspect available shots).",
    )
    parser.add_argument(
        "--list",
        action="store_true",
        help="List available shots for Linux and macOS and exit.",
    )
    parser.add_argument(
        "--mode",
        default="2560x1440@60",
        help="Linux headless output resolution and refresh (default: 2560x1440@60).",
    )
    parser.add_argument(
        "--scale",
        type=float,
        default=1.0,
        help="Linux headless output scale factor (default: 1.0).",
    )
    parser.add_argument(
        "--terminal",
        choices=("kitty", "ghostty"),
        default="kitty",
        help="Terminal emulator to stage showcase panes (default: kitty).",
    )
    parser.add_argument(
        "--wallpaper",
        help="Optional Linux wallpaper image path (default: active hyprpaper wallpaper).",
    )
    parser.add_argument(
        "--waybar-config",
        type=Path,
        default=Path.home() / ".config/waybar/config",
        help="Waybar JSON config template for the headless output.",
    )
    parser.add_argument(
        "--waybar-style",
        type=Path,
        default=Path.home() / ".config/waybar/style.css",
        help="Waybar CSS stylesheet for the headless output.",
    )
    parser.add_argument(
        "--launcher-query",
        default="neovim",
        help="Search query passed to Vicinae for the launcher shot (default: neovim).",
    )
    parser.add_argument(
        "--macos-display",
        type=int,
        default=1,
        help="macOS display index for screencapture -D (default: 1).",
    )
    parser.add_argument(
        "--macos-popup-item",
        default="battery",
        help="SketchyBar item name to expand for the macOS bar shot (default: battery).",
    )
    parser.add_argument(
        "--format",
        choices=("webp", "png"),
        default="webp",
        help="Output image format (default: webp).",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        help="Output directory (default: <repo>/assets/screenshots).",
    )
    parser.add_argument(
        "--live-bar",
        action="store_true",
        help="Use live Waybar/CodexBar/SwayNC data instead of sanitized demo values.",
    )
    parser.add_argument(
        "--no-update-readme",
        action="store_true",
        help="Capture images without rewriting README.md.",
    )
    parser.add_argument(
        "--settle",
        type=float,
        default=7.0,
        help="Seconds to wait after staging terminals before first capture (default: 7.0).",
    )
    parser.add_argument(
        "--keep-stage",
        action="store_true",
        help="Pause before closing showcase windows and removing the headless output.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the capture plan and README block without mutating anything.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.list:
        print("Linux (Hyprland headless):")
        for spec in LINUX_SHOTS.values():
            print(f"  {spec.name:16s} {spec.description}")
        print("macOS (yabai / AeroSpace + SketchyBar):")
        for spec in MACOS_SHOTS.values():
            print(f"  {spec.name:16s} {spec.description}")
        return 0

    plat = detect_platform(args.platform)
    shots = select_shots(plat, args.shots)
    repo_root = find_repo_root(args.root)
    output_dir = (
        args.output_dir.expanduser().resolve()
        if args.output_dir
        else repo_root / "assets/screenshots"
    )
    platform_key = "nixos" if plat == "linux" else "macos"

    if args.dry_run:
        parse_mode(args.mode)
        entries = [
            (
                spec,
                os.path.relpath(
                    output_dir / f"{spec.filename_stem}.{args.format}", repo_root
                ).replace(os.sep, "/"),
            )
            for spec in shots
        ]
        print(f"Platform:   {plat}")
        print(f"Repo root:  {repo_root}")
        print(f"Output dir: {output_dir}")
        if plat == "linux":
            print(f"Headless:   {args.mode} (scale {args.scale})")
            print(f"Waybar:     {args.waybar_config} + {args.waybar_style}")
            print(f"Sanitized:  {not args.live_bar}")
        else:
            print(
                f"Display:    -D {args.macos_display} (popup: {args.macos_popup_item})"
            )
        print(f"Terminal:   {args.terminal}")
        print("Shots:")
        for spec, rel in entries:
            print(f"  - {spec.name} -> {rel}")
        if not args.no_update_readme:
            print("\nREADME block preview:")
            print(render_gallery_markdown(entries))
        return 0

    signal.signal(signal.SIGTERM, signal.default_int_handler)

    if plat == "linux":
        captured = capture_linux_shots(
            repo_root,
            shots,
            mode=args.mode,
            scale=args.scale,
            terminal=args.terminal,
            wallpaper=args.wallpaper,
            waybar_config_path=args.waybar_config.expanduser().resolve(),
            waybar_style_path=args.waybar_style.expanduser().resolve(),
            launcher_query=args.launcher_query,
            output_dir=output_dir,
            image_format=args.format,
            sanitize=not args.live_bar,
            keep_stage=args.keep_stage,
            settle_secs=args.settle,
        )
    else:
        captured = capture_macos_shots(
            repo_root,
            shots,
            terminal=args.terminal,
            display_index=args.macos_display,
            popup_item=args.macos_popup_item,
            output_dir=output_dir,
            image_format=args.format,
            keep_stage=args.keep_stage,
            settle_secs=args.settle,
        )

    if not args.no_update_readme and captured:
        readme_path = repo_root / "README.md"
        entries = [
            (spec, os.path.relpath(path, repo_root).replace(os.sep, "/"))
            for spec, path in captured
        ]
        updated = update_readme_section(
            readme_path.read_text(encoding="utf-8"),
            platform_key,
            entries,
        )
        readme_path.write_text(updated, encoding="utf-8")
        print(f"Updated {readme_path} ({platform_key} section)")

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as err:
        print(f"update-screenshots: {err}", file=sys.stderr)
        sys.exit(1)
