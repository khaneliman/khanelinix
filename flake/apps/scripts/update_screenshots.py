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
from abc import ABC, abstractmethod
from collections.abc import Callable, Iterator, Mapping, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Protocol, TypeVar

T = TypeVar("T")

RECOVERABLE_CLEANUP_ERRORS = (
    OSError,
    RuntimeError,
    ValueError,
    subprocess.SubprocessError,
)


@dataclass(frozen=True)
class ShotSpec:
    name: str
    filename_stem: str
    title: str
    alt: str
    description: str


@dataclass(frozen=True)
class PaneSpec:
    window_class: str
    title: str
    command: tuple[str, ...]


@dataclass(frozen=True)
class LinuxOptions:
    mode: str = "2560x1440@60"
    scale: float = 1.0
    sanitize: bool = True
    waybar_config: Path = field(
        default_factory=lambda: Path.home() / ".config/waybar/config"
    )
    waybar_style: Path = field(
        default_factory=lambda: Path.home() / ".config/waybar/style.css"
    )
    launcher_query: str = "neovim"


@dataclass(frozen=True)
class MacOSOptions:
    display: int | None = None
    popup_item: str = "github"
    island_repo: str = "khanelinix"
    island_title: str = "chore(flake): lock update"


@dataclass(frozen=True)
class CaptureConfig:
    repo_root: Path
    platform_name: str
    shots: tuple[ShotSpec, ...]
    terminal: str
    image_format: str
    output_dir: Path
    settle_secs: float = 7.0
    keep_stage: bool = False
    update_readme: bool = True
    wallpaper: str | None = None
    linux: LinuxOptions = field(default_factory=LinuxOptions)
    macos: MacOSOptions = field(default_factory=MacOSOptions)


@dataclass(frozen=True)
class PlatformSpec:
    name: str
    readme_key: str
    label: str
    shots: Mapping[str, ShotSpec]
    default_shots: tuple[str, ...]
    backend_factory: Callable[[CaptureConfig, CommandRunner], DesktopBackend]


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
        title="GitHub Notifications",
        alt="macOS desktop with SketchyBar GitHub notifications popup open",
        description="SketchyBar with the grouped GitHub notifications popover expanded",
    ),
    "island": ShotSpec(
        name="island",
        filename_stem="macos-island",
        title="Dynamic Island",
        alt="macOS desktop with Dynamic Island SketchyBar notification",
        description="Dynamic Island SketchyBar notification expanded around the notch",
    ),
}

DEFAULT_LINUX_SHOTS = ("desktop", "control-center", "launcher")
DEFAULT_MACOS_SHOTS = ("desktop", "bar", "island")
PREPOPULATED_SKETCHYBAR_POPUPS = (
    "github",
    "battery",
    "power_modes",
    "brew",
    "wifi",
    "tailscale",
)

NVIM_SHOWCASE_CMD: tuple[str, ...] = (
    "nvim",
    "-n",
    "-c",
    (
        "lua vim.notify = function() end; "
        "local function clear() pcall(function() require('snacks').notifier.hide() end) end; "
        "vim.defer_fn(clear, 3500); vim.defer_fn(clear, 6000)"
    ),
    "flake.nix",
)


def sh_quote(value: str) -> str:
    return "'" + value.replace("'", "'\"'\"'") + "'"


def lua_quote(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def resolve_explicit_wallpaper(wallpaper: str | None) -> Path | None:
    if not wallpaper:
        return None
    path = Path(wallpaper).expanduser().resolve()
    if not path.is_file():
        raise RuntimeError(f"Wallpaper file not found: {path}")
    return path


def parse_mode(mode: str) -> tuple[int, int, int]:
    match = re.fullmatch(r"(\d+)x(\d+)(?:@(\d+))?", mode.strip())
    if not match:
        raise ValueError(
            f"Invalid --mode {mode!r}; expected WIDTHxHEIGHT or WIDTHxHEIGHT@HZ."
        )
    return int(match.group(1)), int(match.group(2)), int(match.group(3) or 60)


def compute_headless_position(
    monitors: Sequence[Mapping[str, Any]], gap: int = 640
) -> str:
    max_right = 0
    for mon in monitors:
        scale = float(mon.get("scale") or 1.0)
        logical_w = round(float(mon.get("width", 0)) / scale)
        max_right = max(max_right, int(mon.get("x", 0)) + logical_w)
    return f"{max_right + gap}x0"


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


def select_shots(plat: str, raw_shots: str | None) -> tuple[ShotSpec, ...]:
    spec = PLATFORMS.get(plat)
    if spec is None:
        raise RuntimeError(f"Unsupported platform: {plat}")
    names = (
        [item.strip() for item in raw_shots.split(",") if item.strip()]
        if raw_shots
        else list(spec.default_shots)
    )
    unknown = [name for name in names if name not in spec.shots]
    if unknown:
        raise ValueError(
            f"Unknown {plat} shot(s): {', '.join(unknown)}. "
            f"Available: {', '.join(spec.shots)}"
        )
    return tuple(spec.shots[name] for name in names)


def build_showcase_panes(
    repo_root: Path, shell_bin: str | None = None
) -> tuple[PaneSpec, ...]:
    shell = shell_bin or shutil.which("zsh") or shutil.which("sh") or "sh"
    return (
        PaneSpec(
            window_class="khanelinix-showcase-nvim",
            title="nvim flake.nix",
            command=NVIM_SHOWCASE_CMD,
        ),
        PaneSpec(
            window_class="khanelinix-showcase-yazi",
            title="yazi",
            command=("yazi", str(repo_root / "flake.nix")),
        ),
        PaneSpec(
            window_class="khanelinix-showcase-fetch",
            title="fastfetch",
            command=(shell, "-c", "clear && fastfetch && exec sleep 600"),
        ),
    )


class ProcessHandle(Protocol):
    pid: int
    stdout: Any

    def poll(self) -> int | None: ...
    def terminate(self) -> None: ...
    def kill(self) -> None: ...
    def wait(self, timeout: float | None = None) -> int: ...


class CommandRunner(Protocol):
    def run(
        self,
        argv: Sequence[str],
        *,
        env: Mapping[str, str] | None = None,
        timeout: float = 15.0,
        check: bool = True,
    ) -> subprocess.CompletedProcess[str]: ...

    def spawn(
        self,
        argv: Sequence[str],
        *,
        env: Mapping[str, str] | None = None,
        stdout: Any = subprocess.DEVNULL,
        stderr: Any = subprocess.DEVNULL,
        text: bool = False,
        start_new_session: bool = False,
    ) -> ProcessHandle: ...

    def which(self, name: str) -> str | None: ...
    def sleep(self, seconds: float) -> None: ...
    def monotonic(self) -> float: ...


class SubprocessRunner:
    """Default production CommandRunner backed by subprocess and time."""

    def run(
        self,
        argv: Sequence[str],
        *,
        env: Mapping[str, str] | None = None,
        timeout: float = 15.0,
        check: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            list(argv),
            env=dict(env) if env is not None else None,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=check,
        )

    def spawn(
        self,
        argv: Sequence[str],
        *,
        env: Mapping[str, str] | None = None,
        stdout: Any = subprocess.DEVNULL,
        stderr: Any = subprocess.DEVNULL,
        text: bool = False,
        start_new_session: bool = False,
    ) -> subprocess.Popen[Any]:
        return subprocess.Popen(
            list(argv),
            env=dict(env) if env is not None else None,
            stdout=stdout,
            stderr=stderr,
            text=text,
            start_new_session=start_new_session,
        )

    def which(self, name: str) -> str | None:
        return shutil.which(name)

    def sleep(self, seconds: float) -> None:
        time.sleep(seconds)

    def monotonic(self) -> float:
        return time.monotonic()


def terminate_proc(proc: ProcessHandle) -> None:
    if proc.poll() is not None:
        return
    try:
        proc.terminate()
        proc.wait(timeout=3)
    except (OSError, subprocess.SubprocessError):
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            proc.kill()
            proc.wait(timeout=2)


def poll_until(
    runner: CommandRunner,
    probe: Callable[[], T | None],
    *,
    timeout: float,
    interval: float = 0.15,
) -> T | None:
    deadline = runner.monotonic() + timeout
    while runner.monotonic() < deadline:
        result = probe()
        if result is not None:
            return result
        runner.sleep(interval)
    return None


class TerminalLauncher:
    """Builds and launches sanitized showcase terminal windows."""

    def __init__(self, runner: CommandRunner, terminal: str, *, macos: bool) -> None:
        self.runner = runner
        self.terminal = terminal
        self.macos = macos

    def clean_env(self, base_env: Mapping[str, str]) -> dict[str, str]:
        env = {k: v for k, v in base_env.items() if not k.startswith("DIRENV_")}
        env["DIRENV_LOG_FORMAT"] = ""
        return env

    def build_argv(self, pane: PaneSpec, cwd: Path) -> list[str]:
        if self.terminal == "kitty":
            args = ["kitty"]
            if not self.macos:
                args.extend(["--class", pane.window_class])
            args.extend(["--title", pane.title, "-d", str(cwd), *pane.command])
            return args
        if self.terminal == "ghostty":
            args = ["ghostty"]
            if not self.macos:
                args.append(f"--class={pane.window_class}")
            args.extend(
                [
                    f"--title={pane.title}",
                    f"--working-directory={cwd}",
                    "-e",
                    *pane.command,
                ]
            )
            return args
        raise ValueError(f"Unsupported terminal: {self.terminal}")

    def launch(
        self,
        stack: contextlib.ExitStack,
        pane: PaneSpec,
        cwd: Path,
        env: Mapping[str, str],
    ) -> ProcessHandle:
        proc = self.runner.spawn(
            self.build_argv(pane, cwd),
            env=self.clean_env(env),
            start_new_session=True,
        )
        stack.callback(terminate_proc, proc)
        return proc


class ImageOptimizer:
    """Converts captured PNG frames into optimized WebP or PNG outputs."""

    def __init__(self, runner: CommandRunner) -> None:
        self.runner = runner

    def preflight(self, image_format: str) -> None:
        if image_format == "webp":
            if not self.runner.which("cwebp"):
                raise RuntimeError(
                    "cwebp not found on PATH; install libwebp or pass --format png."
                )
            return
        if image_format != "png":
            raise ValueError(f"Unsupported format: {image_format}")

    def optimize(self, src_png: Path, dst: Path, image_format: str) -> Path:
        self.preflight(image_format)
        dst.parent.mkdir(parents=True, exist_ok=True)
        if image_format == "webp":
            cwebp = self.runner.which("cwebp")
            if not cwebp:
                raise RuntimeError(
                    "cwebp not found on PATH; install libwebp or pass --format png."
                )
            self.runner.run(
                [cwebp, "-quiet", "-q", "92", "-m", "6", str(src_png), "-o", str(dst)],
                timeout=30,
            )
            return dst
        shutil.copy2(src_png, dst)
        oxipng = self.runner.which("oxipng")
        if oxipng:
            self.runner.run(
                [oxipng, "-q", "-o", "4", "--strip", "safe", str(dst)],
                timeout=60,
            )
        return dst


class ReadmeGalleryUpdater:
    """Renders and updates per-platform screenshot blocks in README.md."""

    @staticmethod
    def render_markdown(entries: Sequence[tuple[ShotSpec, str]]) -> str:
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

    def update_text(
        self,
        readme_text: str,
        platform_key: str,
        entries: Sequence[tuple[ShotSpec, str]],
    ) -> str:
        start_marker = f"<!-- screenshots:{platform_key}:start -->"
        end_marker = f"<!-- screenshots:{platform_key}:end -->"
        body = self.render_markdown(entries)
        end_sep = "\n" if body.endswith("</table>") else "\n\n"
        block = f"{start_marker}\n\n{body}{end_sep}{end_marker}"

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

    def update_file(
        self,
        repo_root: Path,
        platform_key: str,
        captured: Sequence[tuple[ShotSpec, Path]],
    ) -> Path:
        readme_path = repo_root / "README.md"
        entries = [
            (spec, os.path.relpath(path, repo_root).replace(os.sep, "/"))
            for spec, path in captured
        ]
        updated = self.update_text(
            readme_path.read_text(encoding="utf-8"),
            platform_key,
            entries,
        )
        readme_path.write_text(updated, encoding="utf-8")
        return readme_path


def discover_hyprland_env(base_env: Mapping[str, str] | None = None) -> dict[str, str]:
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
        sockets = sorted(
            s for s in runtime_dir.glob("wayland-*") if not s.name.endswith(".lock")
        )
        if sockets:
            env["WAYLAND_DISPLAY"] = sockets[0].name
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise RuntimeError(
            "HYPRLAND_INSTANCE_SIGNATURE not found. Run inside an active Hyprland session."
        )
    return env


def build_headless_waybar_config(
    source_config: Any,
    *,
    output_name: str,
    workspace_id: str,
    sanitize: bool,
    demo_dbus_address: str | None,
) -> list[dict[str, Any]]:
    bars = source_config if isinstance(source_config, list) else [source_config]
    selected = next(
        (
            bar
            for bar in bars
            if isinstance(bar, dict)
            and (
                bar.get("output") == "DP-1"
                or "group/stats" in (bar.get("modules-right") or [])
            )
        ),
        None,
    ) or next((bar for bar in bars if isinstance(bar, dict)), None)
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
            notif_mod["exec"] = (
                f"DBUS_SESSION_BUS_ADDRESS={sh_quote(demo_dbus_address)} "
                f"{notif_mod['exec']}"
            )

    return [bar]


class HyprlandClient:
    """Encapsulates Hyprland 0.57+ Lua IPC and polling primitives."""

    def __init__(self, runner: CommandRunner, env: dict[str, str]) -> None:
        self.runner = runner
        self.env = env

    def query_json(self, *args: str) -> Any:
        res = self.runner.run(["hyprctl", "-j", *args], env=self.env)
        return json.loads(res.stdout)

    def eval_lua(self, expr: str) -> str:
        res = self.runner.run(["hyprctl", "eval", expr], env=self.env)
        reply = res.stdout.strip()
        if reply and reply != "ok":
            raise RuntimeError(f"hyprctl eval failed for {expr!r}: {reply}")
        return reply

    def focus_monitor(self, monitor_name: str) -> None:
        self.eval_lua(
            f"hl.dispatch(hl.dsp.focus({{monitor={lua_quote(monitor_name)}}}))"
        )

    def focus_workspace(self, workspace_name: str) -> None:
        self.eval_lua(
            f"hl.dispatch(hl.dsp.focus({{workspace={lua_quote(workspace_name)}}}))"
        )

    def focus_window(self, address: str) -> None:
        self.eval_lua(
            f"hl.dispatch(hl.dsp.focus({{window={lua_quote('address:' + address)}}}))"
        )

    def move_window(self, address: str, workspace_name: str) -> None:
        self.eval_lua(
            "hl.dispatch(hl.dsp.window.move({"
            f"workspace={lua_quote(workspace_name)}, follow=false, "
            f"window={lua_quote('address:' + address)}}}))"
        )

    def create_headless_monitor(
        self,
        stack: contextlib.ExitStack,
        *,
        mode: str,
        scale: float,
    ) -> tuple[str, str, str | None, str | None]:
        width, height, refresh = parse_mode(mode)
        monitors_before = self.query_json("monitors")
        prev_focused = next((m for m in monitors_before if m.get("focused")), None)
        prev_monitor = prev_focused["name"] if prev_focused else None
        prev_workspace = (
            str(prev_focused["activeWorkspace"]["name"])
            if prev_focused and prev_focused.get("activeWorkspace")
            else None
        )
        before_names = {m["name"] for m in monitors_before}
        position = compute_headless_position(monitors_before)

        self.runner.run(["hyprctl", "output", "create", "headless"], env=self.env)
        headless_name = poll_until(
            self.runner,
            lambda: next(
                (
                    m["name"]
                    for m in self.query_json("monitors")
                    if m["name"] not in before_names
                ),
                None,
            ),
            timeout=5.0,
            interval=0.1,
        )
        if not headless_name:
            raise RuntimeError("Hyprland did not create a headless monitor.")

        def teardown() -> None:
            if prev_monitor:
                with contextlib.suppress(*RECOVERABLE_CLEANUP_ERRORS):
                    self.focus_monitor(prev_monitor)
                    if prev_workspace:
                        self.focus_workspace(prev_workspace)
            self.runner.run(
                ["hyprctl", "output", "remove", headless_name],
                env=self.env,
                check=False,
            )

        stack.callback(teardown)

        timing = f"{width}x{height}@{refresh}"
        self.eval_lua(
            f"hl.monitor({{output={lua_quote(headless_name)}, disabled=false, "
            f"mode={lua_quote(timing)}, position={lua_quote(position)}, scale={scale}}})"
        )

        configured = poll_until(
            self.runner,
            lambda: next(
                (
                    m
                    for m in self.query_json("monitors")
                    if m["name"] == headless_name
                    and m.get("width") == width
                    and m.get("height") == height
                ),
                None,
            ),
            timeout=5.0,
            interval=0.1,
        )
        if configured is None:
            raise RuntimeError(
                f"Headless monitor {headless_name} did not reach {width}x{height}."
            )
        return (
            headless_name,
            str(configured["activeWorkspace"]["name"]),
            prev_monitor,
            prev_workspace,
        )

    def resolve_wallpaper(self, explicit: str | None = None) -> str | None:
        explicit_path = resolve_explicit_wallpaper(explicit)
        if explicit_path is not None:
            return str(explicit_path)

        active = self.runner.run(
            ["hyprctl", "hyprpaper", "listactive"], env=self.env, check=False
        )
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

    def apply_wallpaper(self, monitor_name: str, wallpaper_path: str | None) -> None:
        if wallpaper_path:
            self.runner.run(
                [
                    "hyprctl",
                    "hyprpaper",
                    "wallpaper",
                    f"{monitor_name},{wallpaper_path},cover",
                ],
                env=self.env,
                check=False,
            )

    def wait_for_layer(
        self, monitor_name: str, namespace_substring: str, *, timeout: float = 6.0
    ) -> bool:
        needle = namespace_substring.lower()

        def has_layer() -> bool | None:
            levels = self.query_json("layers").get(monitor_name, {}).get("levels", {})
            for entries in levels.values():
                if any(
                    needle in str(entry.get("namespace", "")).lower()
                    for entry in entries
                ):
                    return True
            return None

        return poll_until(self.runner, has_layer, timeout=timeout) is True

    def wait_for_client(
        self, window_class: str, *, timeout: float = 10.0
    ) -> dict[str, Any]:
        client = poll_until(
            self.runner,
            lambda: next(
                (
                    c
                    for c in self.query_json("clients")
                    if c.get("class") == window_class
                ),
                None,
            ),
            timeout=timeout,
        )
        if client is None:
            raise RuntimeError(f"Timed out waiting for window class {window_class!r}.")
        return client


class DemoSwayNC:
    """Runs an isolated SwayNC + dbus-daemon with clean demo notifications."""

    def __init__(self, runner: CommandRunner, env: Mapping[str, str]) -> None:
        self.runner = runner
        self.base_env = dict(env)
        self.dbus_address: str | None = None
        self.demo_env: dict[str, str] | None = None

    def start(self, stack: contextlib.ExitStack, monitor_name: str) -> None:
        if not (self.runner.which("dbus-daemon") and self.runner.which("swaync")):
            return
        dbus_proc = self.runner.spawn(
            ["dbus-daemon", "--session", "--nofork", "--print-address=1"],
            env=self.base_env,
            stdout=subprocess.PIPE,
            text=True,
        )
        stack.callback(terminate_proc, dbus_proc)
        if dbus_proc.stdout is None:
            raise RuntimeError("Isolated demo dbus-daemon did not expose stdout.")
        address = dbus_proc.stdout.readline().strip()
        if not address:
            raise RuntimeError("Failed to start isolated demo dbus-daemon.")

        demo_env = dict(self.base_env)
        demo_env["DBUS_SESSION_BUS_ADDRESS"] = address
        swaync_proc = self.runner.spawn(["swaync"], env=demo_env)
        stack.callback(terminate_proc, swaync_proc)

        ready = poll_until(
            self.runner,
            lambda: (
                True
                if self.runner.run(
                    ["swaync-client", "-sw", "-c"], env=demo_env, check=False
                ).returncode
                == 0
                else None
            ),
            timeout=8.0,
        )
        if not ready:
            raise RuntimeError("Isolated demo swaync did not become ready in time.")

        self.runner.run(
            ["swaync-client", "-sw", "--change-cc-monitor", monitor_name],
            env=demo_env,
            check=False,
        )
        self.runner.run(
            ["swaync-client", "-sw", "--change-noti-monitor", monitor_name],
            env=demo_env,
            check=False,
        )
        if self.runner.which("notify-send"):
            for app, summary, body in (
                (
                    "NixOS",
                    "Generation activated",
                    "khanelinix TokyoNight desktop ready",
                ),
                ("Tailscale", "Tailnet connected", "Fleet routes healthy across peers"),
            ):
                self.runner.run(
                    ["notify-send", "-a", app, summary, body],
                    env=demo_env,
                    check=False,
                )
            self.runner.sleep(0.25)
            self.runner.run(
                ["swaync-client", "-sw", "--hide-all"], env=demo_env, check=False
            )

        self.dbus_address = address
        self.demo_env = demo_env

    @contextlib.contextmanager
    def open_panel(self, hypr: HyprlandClient, monitor_name: str) -> Iterator[None]:
        if not self.demo_env:
            raise RuntimeError("control-center shot requires dbus-daemon and swaync.")
        self.runner.run(["swaync-client", "-sw", "-op"], env=self.demo_env)
        try:
            hypr.wait_for_layer(monitor_name, "swaync", timeout=4.0)
            self.runner.sleep(0.45)
            yield
        finally:
            self.runner.run(
                ["swaync-client", "-sw", "-cp"], env=self.demo_env, check=False
            )
            self.runner.sleep(0.25)


class DesktopBackend(ABC):
    """Platform-specific workspace staging, overlay control, and capture."""

    platform_key: str

    @abstractmethod
    def preflight(self) -> None: ...

    @abstractmethod
    def describe_plan(self, config: CaptureConfig) -> list[str]: ...

    @abstractmethod
    def stage(
        self,
        stack: contextlib.ExitStack,
        tmp_dir: Path,
        panes: Sequence[PaneSpec],
    ) -> None: ...

    @abstractmethod
    def open_overlay(
        self, shot_name: str
    ) -> contextlib.AbstractContextManager[bool]: ...

    @abstractmethod
    def capture_frame(self, raw_png: Path, *, move_cursor_off: bool = True) -> None: ...


class HyprlandBackend(DesktopBackend):
    """Captures screenshots on a headless Hyprland output without disrupting live screens."""

    platform_key = "nixos"

    def __init__(
        self,
        config: CaptureConfig,
        runner: CommandRunner,
        *,
        env: dict[str, str] | None = None,
    ) -> None:
        self.config = config
        self.options = config.linux
        self.runner = runner
        self._explicit_env = env
        self._resolved_env: dict[str, str] | None = None
        self._hypr: HyprlandClient | None = None
        self._demo_swaync: DemoSwayNC | None = None
        self._headless_name: str | None = None
        self._prev_monitor: str | None = None

    def preflight(self) -> None:
        parse_mode(self.options.mode)
        resolve_explicit_wallpaper(self.config.wallpaper)
        if not self.runner.which("grim"):
            raise RuntimeError("grim not found on PATH.")
        if not self.runner.which(self.config.terminal):
            raise RuntimeError(f"{self.config.terminal} not found on PATH.")
        shot_names = {shot.name for shot in self.config.shots}
        if "control-center" in shot_names and not (
            self.runner.which("dbus-daemon")
            and self.runner.which("swaync")
            and self.runner.which("swaync-client")
        ):
            raise RuntimeError(
                "control-center shot requires dbus-daemon, swaync, and swaync-client on PATH."
            )
        if "launcher" in shot_names and not self.runner.which("vicinae"):
            raise RuntimeError("vicinae not found on PATH.")
        self._resolved_env = (
            dict(self._explicit_env)
            if self._explicit_env is not None
            else discover_hyprland_env()
        )

    def describe_plan(self, config: CaptureConfig) -> list[str]:
        parse_mode(config.linux.mode)
        return [
            f"Headless:   {config.linux.mode} (scale {config.linux.scale})",
            f"Waybar:     {config.linux.waybar_config} + {config.linux.waybar_style}",
            f"Sanitized:  {config.linux.sanitize}",
        ]

    def stage(
        self,
        stack: contextlib.ExitStack,
        tmp_dir: Path,
        panes: Sequence[PaneSpec],
    ) -> None:
        env = (
            self._resolved_env
            if self._resolved_env is not None
            else (
                dict(self._explicit_env)
                if self._explicit_env is not None
                else discover_hyprland_env()
            )
        )
        hypr = HyprlandClient(self.runner, env)
        self._hypr = hypr

        wallpaper = hypr.resolve_wallpaper(self.config.wallpaper)
        headless_name, headless_ws, prev_monitor, _ = hypr.create_headless_monitor(
            stack, mode=self.options.mode, scale=self.options.scale
        )
        self._headless_name = headless_name
        self._prev_monitor = prev_monitor

        hypr.apply_wallpaper(headless_name, wallpaper)

        demo_swaync = DemoSwayNC(self.runner, env)
        if self.options.sanitize or any(
            s.name == "control-center" for s in self.config.shots
        ):
            demo_swaync.start(stack, headless_name)
        self._demo_swaync = demo_swaync

        self._start_headless_waybar(
            stack, tmp_dir, hypr, headless_name, headless_ws, demo_swaync.dbus_address
        )

        hypr.focus_monitor(headless_name)
        launcher = TerminalLauncher(self.runner, self.config.terminal, macos=False)
        nvim_address: str | None = None

        for idx, pane in enumerate(panes):
            launcher.launch(stack, pane, self.config.repo_root, env)
            client = hypr.wait_for_client(pane.window_class, timeout=10.0)
            if idx == 0:
                nvim_address = client["address"]
            if str(client.get("workspace", {}).get("name")) != headless_ws:
                hypr.move_window(client["address"], headless_ws)
            if idx == 1:
                hypr.focus_window(client["address"])
            self.runner.sleep(0.25)

        self.runner.sleep(0.5)
        if nvim_address:
            hypr.focus_window(nvim_address)

    def _start_headless_waybar(
        self,
        stack: contextlib.ExitStack,
        tmp_dir: Path,
        hypr: HyprlandClient,
        headless_name: str,
        headless_ws: str,
        demo_dbus_address: str | None,
    ) -> None:
        cfg_path = self.options.waybar_config.expanduser().resolve()
        style_path = self.options.waybar_style.expanduser().resolve()
        if not (
            cfg_path.is_file() and style_path.is_file() and self.runner.which("waybar")
        ):
            return
        raw_cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
        headless_cfg = build_headless_waybar_config(
            raw_cfg,
            output_name=headless_name,
            workspace_id=headless_ws,
            sanitize=self.options.sanitize,
            demo_dbus_address=demo_dbus_address,
        )
        cfg_file = tmp_dir / "waybar-config.json"
        cfg_file.write_text(json.dumps(headless_cfg), encoding="utf-8")
        wb_proc = self.runner.spawn(
            ["waybar", "-c", str(cfg_file), "-s", str(style_path)],
            env=hypr.env,
        )
        stack.callback(terminate_proc, wb_proc)
        hypr.wait_for_layer(headless_name, "waybar", timeout=6.0)

    def _require_staged(self) -> tuple[HyprlandClient, str]:
        if self._hypr is None or self._headless_name is None:
            raise RuntimeError("HyprlandBackend.stage() must run before capture.")
        return self._hypr, self._headless_name

    @contextlib.contextmanager
    def open_overlay(self, shot_name: str) -> Iterator[bool]:
        hypr, headless_name = self._require_staged()
        if shot_name == "desktop":
            yield True
            return
        if shot_name == "control-center":
            if self._demo_swaync is None:
                raise RuntimeError("control-center shot requires isolated DemoSwayNC.")
            with self._demo_swaync.open_panel(hypr, headless_name):
                yield True
            return
        if shot_name == "launcher":
            if not self.runner.which("vicinae"):
                raise RuntimeError("vicinae not found on PATH.")
            hypr.focus_monitor(headless_name)
            open_cmd = ["vicinae", "open"]
            if self.options.launcher_query:
                open_cmd.extend(["-q", self.options.launcher_query])
            self.runner.run(open_cmd, env=hypr.env)
            try:
                hypr.wait_for_layer(headless_name, "vicinae", timeout=4.0)
                self.runner.sleep(0.55)
                yield False
            finally:
                self.runner.run(["vicinae", "close"], env=hypr.env, check=False)
                self.runner.sleep(0.25)
            return
        raise ValueError(f"Unsupported Linux shot: {shot_name}")

    def capture_frame(self, raw_png: Path, *, move_cursor_off: bool = True) -> None:
        hypr, headless_name = self._require_staged()
        if move_cursor_off and self._prev_monitor:
            with contextlib.suppress(*RECOVERABLE_CLEANUP_ERRORS):
                hypr.focus_monitor(self._prev_monitor)
            self.runner.sleep(0.15)
        self.runner.run(["grim", "-o", headless_name, str(raw_png)], env=hypr.env)


@dataclass(frozen=True)
class MacOSCaptureTarget:
    display_index: int
    frame: tuple[int, int, int, int] | None = None


class MacOSWindowManager(ABC):
    """Strategy interface for staging spaces and windows on macOS."""

    @abstractmethod
    def prepare_space(
        self,
        stack: contextlib.ExitStack,
        requested_display: int | None,
        wallpaper: str | None,
    ) -> MacOSCaptureTarget: ...

    @abstractmethod
    def after_pane_launch(
        self,
        stack: contextlib.ExitStack,
        pane_index: int,
        pane: PaneSpec,
        proc: ProcessHandle,
    ) -> None: ...

    @abstractmethod
    def focus_primary_pane(self) -> None: ...


@dataclass(frozen=True)
class _SpaceRef:
    space_id: Any
    index: int | None

    @classmethod
    def from_obj(cls, space: Mapping[str, Any] | None) -> _SpaceRef:
        if space is None:
            return cls(None, None)
        return cls(space.get("id"), int(space["index"]))

    def resolve(self, spaces: Sequence[Mapping[str, Any]]) -> int | None:
        if self.space_id is not None:
            for space in spaces:
                if space.get("id") == self.space_id and "index" in space:
                    return int(space["index"])
        return self.index


class YabaiSpaceManager(MacOSWindowManager):
    """Creates a space on the target display, tracks BSP panes, and restores cleanly."""

    def __init__(self, runner: CommandRunner) -> None:
        self.runner = runner
        self._showcase_space: int | None = None
        self._nvim_window_id: int | None = None
        self._seen_window_ids: set[int] = set()

    def _query_json(self, *args: str) -> Any:
        return json.loads(self.runner.run(["yabai", "-m", "query", *args]).stdout)

    def _query_list_safe(self, flag: str) -> list[dict[str, Any]]:
        res = self.runner.run(["yabai", "-m", "query", flag], check=False)
        if res.returncode != 0 or not res.stdout.strip():
            return []
        try:
            data = json.loads(res.stdout)
        except json.JSONDecodeError:
            return []
        return data if isinstance(data, list) else []

    @staticmethod
    def _space_key(space: Mapping[str, Any]) -> tuple[str, Any]:
        return ("id", space["id"]) if "id" in space else ("index", int(space["index"]))

    @staticmethod
    def _select_target_display(
        displays: Sequence[Mapping[str, Any]],
        prev_display_obj: Mapping[str, Any] | None,
        requested_display: int | None,
    ) -> Mapping[str, Any]:
        if requested_display is None:
            if prev_display_obj is None:
                raise RuntimeError("yabai returned no displays.")
            return prev_display_obj
        match = next(
            (d for d in displays if int(d["index"]) == requested_display), None
        )
        if match is None:
            available = ", ".join(str(d["index"]) for d in displays)
            raise RuntimeError(
                f"Display {requested_display} not found in yabai (available: {available})."
            )
        return match

    @staticmethod
    def _find_empty_space(
        target_spaces: Sequence[Mapping[str, Any]],
        windows: Sequence[Mapping[str, Any]],
    ) -> Mapping[str, Any] | None:
        non_sticky_ids = {
            int(w["id"])
            for w in windows
            if "id" in w and not w.get("is-sticky") and not w.get("is-hidden")
        }
        empties = [
            s
            for s in target_spaces
            if not s.get("is-native-fullscreen")
            and not any(int(wid) in non_sticky_ids for wid in (s.get("windows") or []))
        ]
        if not empties:
            return None
        # Prefer unlabeled empty spaces (e.g., spare space 8), then highest index.
        return max(
            empties,
            key=lambda s: (0 if s.get("label") else 1, int(s["index"])),
        )

    def _hide_sticky_overlays(
        self,
        stack: contextlib.ExitStack,
        windows: Sequence[Mapping[str, Any]],
    ) -> None:
        sticky_ids = [
            int(w["id"])
            for w in windows
            if "id" in w
            and w.get("is-sticky")
            and w.get("is-floating")
            and not w.get("is-hidden")
            and "sketchybar" not in str(w.get("app", "")).lower()
        ]
        if not sticky_ids:
            return

        def restore_opacity() -> None:
            for wid in sticky_ids:
                self.runner.run(
                    ["yabai", "-m", "window", str(wid), "--opacity", "0.0"],
                    check=False,
                )

        stack.callback(restore_opacity)
        for wid in sticky_ids:
            self.runner.run(
                ["yabai", "-m", "window", str(wid), "--opacity", "0.001"],
                check=False,
            )

    def _restore_spaces(
        self,
        *,
        target_display: int,
        prev_display: int | None,
        prev_target_space: _SpaceRef,
        prev_space: _SpaceRef,
        showcase_space: _SpaceRef,
        destroy_showcase: bool,
        prev_showcase_layout: str | None = None,
    ) -> None:
        self.runner.sleep(0.3)
        current_spaces = self._query_list_safe("--spaces")
        target_restore = prev_target_space.resolve(current_spaces)
        current_showcase = showcase_space.resolve(current_spaces)
        if (
            not destroy_showcase
            and current_showcase is not None
            and prev_showcase_layout
            and prev_showcase_layout != "bsp"
        ):
            self.runner.run(
                [
                    "yabai",
                    "-m",
                    "config",
                    "--space",
                    str(current_showcase),
                    "layout",
                    prev_showcase_layout,
                ],
                check=False,
            )
        if target_restore is not None and target_restore != current_showcase:
            self.runner.run(
                ["yabai", "-m", "space", "--focus", str(target_restore)],
                check=False,
            )
        if destroy_showcase and current_showcase is not None:
            self.runner.run(
                ["yabai", "-m", "space", "--destroy", str(current_showcase)],
                check=False,
            )
        after_destroy = self._query_list_safe("--spaces")
        final_prev_space = prev_space.resolve(after_destroy)
        if prev_display is not None and prev_display != target_display:
            self.runner.run(
                ["yabai", "-m", "display", "--focus", str(prev_display)],
                check=False,
            )
        if final_prev_space is not None and (
            prev_display != target_display or final_prev_space != target_restore
        ):
            self.runner.run(
                ["yabai", "-m", "space", "--focus", str(final_prev_space)],
                check=False,
            )

    def prepare_space(
        self,
        stack: contextlib.ExitStack,
        requested_display: int | None,
        wallpaper: str | None,
    ) -> MacOSCaptureTarget:
        wp_path = resolve_explicit_wallpaper(wallpaper)
        displays = self._query_json("--displays")
        spaces_before = self._query_json("--spaces")

        prev_display_obj = next(
            (d for d in displays if d.get("has-focus")),
            displays[0] if displays else None,
        )
        prev_display = int(prev_display_obj["index"]) if prev_display_obj else None
        prev_space = _SpaceRef.from_obj(
            next((s for s in spaces_before if s.get("has-focus")), None)
        )
        target_display_obj = self._select_target_display(
            displays, prev_display_obj, requested_display
        )
        target_display = int(target_display_obj["index"])
        target_spaces_before = [
            s for s in spaces_before if int(s.get("display", -1)) == target_display
        ]
        prev_target_space = _SpaceRef.from_obj(
            next(
                (s for s in target_spaces_before if s.get("is-visible")),
                next((s for s in target_spaces_before if s.get("has-focus")), None),
            )
        )
        before_keys = {self._space_key(s) for s in target_spaces_before}
        windows_before = self._query_list_safe("--windows")
        self._seen_window_ids = {int(w["id"]) for w in windows_before if "id" in w}

        if target_display != prev_display:
            self.runner.run(["yabai", "-m", "display", "--focus", str(target_display)])
        self.runner.run(
            ["yabai", "-m", "space", "--create", str(target_display)], check=False
        )

        def find_created_space() -> dict[str, Any] | None:
            candidates = [
                s
                for s in self._query_list_safe("--spaces")
                if int(s.get("display", -1)) == target_display
                and self._space_key(s) not in before_keys
            ]
            if not candidates:
                return None
            return max(candidates, key=lambda s: int(s["index"]))

        showcase_obj: Mapping[str, Any] | None = poll_until(
            self.runner, find_created_space, timeout=1.5, interval=0.15
        )
        destroy_showcase = showcase_obj is not None
        if showcase_obj is None:
            showcase_obj = self._find_empty_space(target_spaces_before, windows_before)
        if showcase_obj is None:
            raise RuntimeError(
                f"yabai did not create a new space on display {target_display} "
                "and no empty space was found to reuse."
            )
        showcase_ref = _SpaceRef.from_obj(showcase_obj)
        prev_showcase_layout = (
            str(showcase_obj["type"])
            if isinstance(showcase_obj.get("type"), str)
            else None
        )
        self._showcase_space = showcase_ref.index

        self._hide_sticky_overlays(stack, windows_before)
        stack.callback(
            self._restore_spaces,
            target_display=target_display,
            prev_display=prev_display,
            prev_target_space=prev_target_space,
            prev_space=prev_space,
            showcase_space=showcase_ref,
            destroy_showcase=destroy_showcase,
            prev_showcase_layout=prev_showcase_layout,
        )

        if not showcase_obj.get("has-focus"):
            self.runner.run(
                ["yabai", "-m", "space", "--focus", str(showcase_ref.index)]
            )
        self.runner.run(
            [
                "yabai",
                "-m",
                "config",
                "--space",
                str(showcase_ref.index),
                "layout",
                "bsp",
            ],
            check=False,
        )
        self.runner.sleep(0.4)

        if wp_path is not None:
            escaped = str(wp_path).replace("\\", "\\\\").replace('"', '\\"')
            self.runner.run(
                [
                    "osascript",
                    "-e",
                    f'tell application "Finder" to set desktop picture to POSIX file "{escaped}"',
                ],
                check=False,
            )

        frame_dict = target_display_obj.get("frame")
        frame = (
            (
                round(float(frame_dict["x"])),
                round(float(frame_dict["y"])),
                round(float(frame_dict["w"])),
                round(float(frame_dict["h"])),
            )
            if isinstance(frame_dict, Mapping)
            else None
        )
        return MacOSCaptureTarget(display_index=target_display, frame=frame)

    def _wait_for_window(
        self, proc: ProcessHandle, pane: PaneSpec, *, timeout: float = 6.0
    ) -> tuple[dict[str, Any] | None, bool]:
        def find() -> tuple[dict[str, Any], bool] | None:
            windows = self._query_list_safe("--windows")
            pid_match = next(
                (
                    w
                    for w in windows
                    if int(w.get("pid", -1)) == proc.pid
                    and int(w.get("id", -1)) not in self._seen_window_ids
                ),
                None,
            )
            if pid_match is not None:
                return pid_match, False
            if proc.poll() is not None:
                unseen = [
                    w
                    for w in windows
                    if "id" in w and int(w["id"]) not in self._seen_window_ids
                ]
                if unseen:
                    title_match = next(
                        (
                            w
                            for w in unseen
                            if pane.title.lower() in str(w.get("title", "")).lower()
                        ),
                        unseen[-1],
                    )
                    return title_match, True
            return None

        match = poll_until(self.runner, find, timeout=timeout)
        return match if match is not None else (None, False)

    def after_pane_launch(
        self,
        stack: contextlib.ExitStack,
        pane_index: int,
        pane: PaneSpec,
        proc: ProcessHandle,
    ) -> None:
        if self._showcase_space is None:
            return
        win, delegated = self._wait_for_window(proc, pane)
        if win is None:
            self.runner.sleep(0.35)
            return
        win_id = int(win["id"])
        self._seen_window_ids.add(win_id)
        if delegated:
            stack.callback(
                lambda wid=win_id: self.runner.run(
                    ["yabai", "-m", "window", "--close", str(wid)], check=False
                )
            )
        if int(win.get("space", -1)) != self._showcase_space:
            self.runner.run(
                [
                    "yabai",
                    "-m",
                    "window",
                    str(win_id),
                    "--space",
                    str(self._showcase_space),
                ],
                check=False,
            )
        if pane_index == 0:
            self._nvim_window_id = win_id
        elif pane_index == 1:
            self.runner.run(
                ["yabai", "-m", "window", "--focus", str(win_id)], check=False
            )
        self.runner.sleep(0.25)

    def focus_primary_pane(self) -> None:
        if self._nvim_window_id is not None:
            self.runner.sleep(0.4)
            self.runner.run(
                ["yabai", "-m", "window", "--focus", str(self._nvim_window_id)],
                check=False,
            )


class AeroSpaceManager(MacOSWindowManager):
    """Stages a temporary AeroSpace showcase workspace and restores focus."""

    def __init__(self, runner: CommandRunner) -> None:
        self.runner = runner

    def prepare_space(
        self,
        stack: contextlib.ExitStack,
        requested_display: int | None,
        wallpaper: str | None,
    ) -> MacOSCaptureTarget:
        del wallpaper
        prev_workspace = self.runner.run(
            ["aerospace", "list-workspaces", "--focused"]
        ).stdout.strip()
        focused_mon = self.runner.run(
            ["aerospace", "list-monitors", "--focused", "--format", "%{monitor-id}"],
            check=False,
        ).stdout.strip()
        default_display = int(focused_mon) if focused_mon.isdigit() else 1
        display_index = (
            requested_display if requested_display is not None else default_display
        )

        self.runner.run(["aerospace", "workspace", "showcase"])
        if prev_workspace:
            stack.callback(
                lambda: self.runner.run(
                    ["aerospace", "workspace", prev_workspace], check=False
                )
            )
        self.runner.sleep(0.3)
        return MacOSCaptureTarget(display_index=display_index)

    def after_pane_launch(
        self,
        stack: contextlib.ExitStack,
        pane_index: int,
        pane: PaneSpec,
        proc: ProcessHandle,
    ) -> None:
        del stack, pane_index, pane, proc
        self.runner.sleep(0.4)

    def focus_primary_pane(self) -> None:
        pass


class FallbackMacOSManager(MacOSWindowManager):
    """Fallback macOS staging when neither yabai nor AeroSpace is active."""

    def __init__(self, runner: CommandRunner) -> None:
        self.runner = runner

    def prepare_space(
        self,
        stack: contextlib.ExitStack,
        requested_display: int | None,
        wallpaper: str | None,
    ) -> MacOSCaptureTarget:
        del stack, wallpaper
        return MacOSCaptureTarget(display_index=requested_display or 1)

    def after_pane_launch(
        self,
        stack: contextlib.ExitStack,
        pane_index: int,
        pane: PaneSpec,
        proc: ProcessHandle,
    ) -> None:
        del stack, pane_index, pane, proc
        self.runner.sleep(0.4)

    def focus_primary_pane(self) -> None:
        pass


def detect_macos_wm(runner: CommandRunner) -> MacOSWindowManager:
    if runner.which("yabai"):
        probe = runner.run(["yabai", "-m", "query", "--spaces"], check=False)
        if probe.returncode == 0:
            return YabaiSpaceManager(runner)
    if runner.which("aerospace"):
        probe = runner.run(["aerospace", "list-workspaces", "--focused"], check=False)
        if probe.returncode == 0:
            return AeroSpaceManager(runner)
    return FallbackMacOSManager(runner)


class SketchyBarPopup:
    """Validates and toggles a SketchyBar popup item safely."""

    def __init__(self, runner: CommandRunner) -> None:
        self.runner = runner

    def validate_item(self, item_name: str) -> None:
        if not self.runner.which("sketchybar"):
            raise RuntimeError("sketchybar not found on PATH.")
        res = self.runner.run(["sketchybar", "--query", item_name], check=False)
        if res.returncode != 0 or not res.stdout.strip():
            raise RuntimeError(
                f"SketchyBar item {item_name!r} was not found. "
                f"Known pre-populated items: {', '.join(PREPOPULATED_SKETCHYBAR_POPUPS)}."
            )
        try:
            payload = json.loads(res.stdout)
        except json.JSONDecodeError as err:
            raise RuntimeError(
                f"Could not parse sketchybar --query {item_name!r}: {err}"
            ) from err
        popup_items = (payload.get("popup") or {}).get("items")
        if not popup_items:
            raise RuntimeError(
                f"SketchyBar item {item_name!r} has no pre-populated popup items "
                f"(it renders lazily on click/hover). Use one of: "
                f"{', '.join(PREPOPULATED_SKETCHYBAR_POPUPS)}."
            )

    @contextlib.contextmanager
    def open(self, item_name: str) -> Iterator[None]:
        self.validate_item(item_name)
        self.runner.run(["sketchybar", "--set", item_name, "popup.drawing=on"])
        try:
            self.runner.sleep(0.5)
            yield
        finally:
            self.runner.run(
                ["sketchybar", "--set", item_name, "popup.drawing=off"],
                check=False,
            )
            self.runner.sleep(0.25)


class DynamicIslandOverlay:
    """Triggers a sanitized Dynamic Island SketchyBar notification for capture."""

    def __init__(self, runner: CommandRunner) -> None:
        self.runner = runner

    def preflight(self) -> None:
        if not self.runner.which("dynamic-island-sketchybar"):
            raise RuntimeError("dynamic-island-sketchybar not found on PATH.")

    @contextlib.contextmanager
    def open(self, repo: str, title: str) -> Iterator[None]:
        self.preflight()
        self.runner.run(
            [
                "dynamic-island-sketchybar",
                "--trigger",
                "github_notification",
                "COUNT=1",
                f"REPO={repo}",
                f"TITLE={title}",
            ]
        )
        self.runner.sleep(0.65)
        yield


class MacOSBackend(DesktopBackend):
    """Captures macOS screenshots on a temporary yabai/AeroSpace space with SketchyBar."""

    platform_key = "macos"

    def __init__(
        self,
        config: CaptureConfig,
        runner: CommandRunner,
        *,
        wm: MacOSWindowManager | None = None,
        env: Mapping[str, str] | None = None,
    ) -> None:
        self.config = config
        self.options = config.macos
        self.runner = runner
        self._wm = wm
        self._env = dict(os.environ if env is None else env)
        self._popup = SketchyBarPopup(runner)
        self._island = DynamicIslandOverlay(runner)
        self._target: MacOSCaptureTarget | None = None

    def preflight(self) -> None:
        resolve_explicit_wallpaper(self.config.wallpaper)
        if not self.runner.which(self.config.terminal):
            raise RuntimeError(f"{self.config.terminal} not found on PATH.")
        shot_names = {shot.name for shot in self.config.shots}
        if "bar" in shot_names:
            self._popup.validate_item(self.options.popup_item)
        if "island" in shot_names:
            self._island.preflight()

    def describe_plan(self, config: CaptureConfig) -> list[str]:
        display_label = (
            f"display {config.macos.display}"
            if config.macos.display is not None
            else "focused display"
        )
        return [
            f"Display:    {display_label} (popup: {config.macos.popup_item})",
        ]

    def stage(
        self,
        stack: contextlib.ExitStack,
        tmp_dir: Path,
        panes: Sequence[PaneSpec],
    ) -> None:
        del tmp_dir
        caffeinate = self.runner.which("caffeinate")
        if caffeinate:
            caff_proc = self.runner.spawn([caffeinate, "-u", "-d"])
            stack.callback(terminate_proc, caff_proc)
            self.runner.sleep(0.3)
        wm = self._wm or detect_macos_wm(self.runner)
        self._target = wm.prepare_space(
            stack, self.options.display, self.config.wallpaper
        )
        launcher = TerminalLauncher(self.runner, self.config.terminal, macos=True)
        for idx, pane in enumerate(panes):
            proc = launcher.launch(stack, pane, self.config.repo_root, self._env)
            wm.after_pane_launch(stack, idx, pane, proc)
        wm.focus_primary_pane()

    @contextlib.contextmanager
    def open_overlay(self, shot_name: str) -> Iterator[bool]:
        if shot_name == "desktop":
            yield False
            return
        if shot_name == "bar":
            with self._popup.open(self.options.popup_item):
                yield False
            return
        if shot_name == "island":
            with self._island.open(self.options.island_repo, self.options.island_title):
                yield False
            return
        raise ValueError(f"Unsupported macOS shot: {shot_name}")

    def capture_frame(self, raw_png: Path, *, move_cursor_off: bool = True) -> None:
        del move_cursor_off
        if self._target is None:
            raise RuntimeError("MacOSBackend.stage() must run before capture.")
        cmd = ["/usr/sbin/screencapture", "-x"]
        if self._target.frame is not None:
            x, y, w, h = self._target.frame
            cmd.extend(["-R", f"{x},{y},{w},{h}"])
        else:
            cmd.extend(["-D", str(self._target.display_index)])
        cmd.append(str(raw_png))
        self.runner.run(cmd)


PLATFORMS: dict[str, PlatformSpec] = {
    "linux": PlatformSpec(
        name="linux",
        readme_key="nixos",
        label="Linux (Hyprland headless)",
        shots=LINUX_SHOTS,
        default_shots=DEFAULT_LINUX_SHOTS,
        backend_factory=HyprlandBackend,
    ),
    "macos": PlatformSpec(
        name="macos",
        readme_key="macos",
        label="macOS (yabai / AeroSpace + SketchyBar)",
        shots=MACOS_SHOTS,
        default_shots=DEFAULT_MACOS_SHOTS,
        backend_factory=MacOSBackend,
    ),
}


class ScreenshotSession:
    """Shared cross-platform orchestration for staging, capturing, and updating README."""

    def __init__(
        self,
        config: CaptureConfig,
        backend: DesktopBackend,
        runner: CommandRunner,
        optimizer: ImageOptimizer,
        readme_updater: ReadmeGalleryUpdater,
    ) -> None:
        self.config = config
        self.backend = backend
        self.runner = runner
        self.optimizer = optimizer
        self.readme_updater = readme_updater

    def run_dry(self) -> int:
        plan_lines = self.backend.describe_plan(self.config)
        entries = [
            (
                spec,
                os.path.relpath(
                    self.config.output_dir
                    / f"{spec.filename_stem}.{self.config.image_format}",
                    self.config.repo_root,
                ).replace(os.sep, "/"),
            )
            for spec in self.config.shots
        ]
        print(f"Platform:   {self.config.platform_name}")
        print(f"Repo root:  {self.config.repo_root}")
        print(f"Output dir: {self.config.output_dir}")
        for line in plan_lines:
            print(line)
        print(f"Terminal:   {self.config.terminal}")
        print("Shots:")
        for spec, rel in entries:
            print(f"  - {spec.name} -> {rel}")
        if self.config.update_readme:
            print("\nREADME block preview:")
            print(self.readme_updater.render_markdown(entries))
        return 0

    def execute(self) -> list[tuple[ShotSpec, Path]]:
        self.optimizer.preflight(self.config.image_format)
        self.backend.preflight()

        captured: list[tuple[ShotSpec, Path]] = []
        panes = build_showcase_panes(
            self.config.repo_root,
            shell_bin=self.runner.which("zsh") or self.runner.which("sh") or "sh",
        )

        with (
            tempfile.TemporaryDirectory(prefix="khanelinix-screenshots-") as tmp,
            contextlib.ExitStack() as stack,
        ):
            tmp_dir = Path(tmp)
            self.backend.stage(stack, tmp_dir, panes)
            self.runner.sleep(self.config.settle_secs)

            for spec in self.config.shots:
                with self.backend.open_overlay(spec.name) as move_cursor_off:
                    raw_png = tmp_dir / f"{spec.filename_stem}.png"
                    self.backend.capture_frame(raw_png, move_cursor_off=move_cursor_off)
                dest = (
                    self.config.output_dir
                    / f"{spec.filename_stem}.{self.config.image_format}"
                )
                self.optimizer.optimize(raw_png, dest, self.config.image_format)
                captured.append((spec, dest))
                size_kb = dest.stat().st_size // 1024 if dest.exists() else 0
                print(f"Captured {spec.name} -> {dest} ({size_kb} KB)")

            if self.config.keep_stage:
                input("Stage kept open (--keep-stage). Press Enter to clean up...")

        if self.config.update_readme and captured:
            readme_path = self.readme_updater.update_file(
                self.config.repo_root,
                self.backend.platform_key,
                captured,
            )
            print(f"Updated {readme_path} ({self.backend.platform_key} section)")

        return captured


def create_backend(config: CaptureConfig, runner: CommandRunner) -> DesktopBackend:
    spec = PLATFORMS.get(config.platform_name)
    if spec is None:
        raise RuntimeError(f"Unsupported platform: {config.platform_name}")
    return spec.backend_factory(config, runner)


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
        help="Optional wallpaper image path (Hyprland cover wallpaper or macOS desktop picture).",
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
        default=None,
        help="macOS display index (default: currently focused display).",
    )
    parser.add_argument(
        "--macos-popup-item",
        default="github",
        help="SketchyBar item name to expand for the macOS bar shot (default: github).",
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
        help="Use live Waybar/SwayNC data instead of sanitized demo values.",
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
        help="Pause before closing showcase windows and removing the temporary space/output.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the capture plan and README block without mutating anything.",
    )
    return parser


def main(argv: list[str] | None = None, *, runner: CommandRunner | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.list:
        for platform_spec in PLATFORMS.values():
            print(f"{platform_spec.label}:")
            for spec in platform_spec.shots.values():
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
    config = CaptureConfig(
        repo_root=repo_root,
        platform_name=plat,
        shots=shots,
        terminal=args.terminal,
        image_format=args.format,
        output_dir=output_dir,
        settle_secs=args.settle,
        keep_stage=args.keep_stage,
        update_readme=not args.no_update_readme,
        wallpaper=args.wallpaper,
        linux=LinuxOptions(
            mode=args.mode,
            scale=args.scale,
            sanitize=not args.live_bar,
            waybar_config=args.waybar_config,
            waybar_style=args.waybar_style,
            launcher_query=args.launcher_query,
        ),
        macos=MacOSOptions(
            display=args.macos_display,
            popup_item=args.macos_popup_item,
        ),
    )

    active_runner = runner or SubprocessRunner()
    backend = create_backend(config, active_runner)
    session = ScreenshotSession(
        config=config,
        backend=backend,
        runner=active_runner,
        optimizer=ImageOptimizer(active_runner),
        readme_updater=ReadmeGalleryUpdater(),
    )

    if args.dry_run:
        return session.run_dry()

    signal.signal(signal.SIGTERM, signal.default_int_handler)
    session.execute()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as err:
        print(f"update-screenshots: {err}", file=sys.stderr)
        sys.exit(1)
