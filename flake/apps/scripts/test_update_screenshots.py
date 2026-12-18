import contextlib
import io
import json
import subprocess
import tempfile
import unittest
from collections.abc import Callable, Mapping, Sequence
from pathlib import Path
from typing import Any
from unittest.mock import patch

import update_screenshots as us


class FakeProcess:
    def __init__(
        self,
        pid: int,
        argv: Sequence[str],
        *,
        stdout_text: str = "",
        exited: bool = False,
        on_terminate: Callable[[], None] | None = None,
    ) -> None:
        self.pid = pid
        self.argv = list(argv)
        self.stdout = io.StringIO(stdout_text) if stdout_text else None
        self._returncode: int | None = 0 if exited else None
        self.terminated = False
        self.killed = False
        self._on_terminate = on_terminate

    def poll(self) -> int | None:
        return self._returncode

    def terminate(self) -> None:
        self.terminated = True
        self._returncode = 0
        if self._on_terminate is not None:
            self._on_terminate()

    def kill(self) -> None:
        self.killed = True
        self._returncode = -9

    def wait(self, timeout: float | None = None) -> int:
        del timeout
        if self._returncode is None:
            self._returncode = 0
        return self._returncode


class FakeRunner:
    """In-memory CommandRunner for deterministic cross-platform tests."""

    def __init__(
        self,
        *,
        bins: Mapping[str, str | None] | None = None,
        run_handler: Callable[
            [list[str], Mapping[str, str] | None, bool],
            subprocess.CompletedProcess[str],
        ]
        | None = None,
        spawn_handler: Callable[[list[str], Mapping[str, str] | None, int], FakeProcess]
        | None = None,
    ) -> None:
        self.bins = dict(bins or {})
        self.run_handler = run_handler
        self.spawn_handler = spawn_handler
        self.commands: list[list[str]] = []
        self.events: list[tuple[str, Any]] = []
        self.spawned: list[tuple[list[str], dict[str, str] | None, FakeProcess]] = []
        self._now = 0.0
        self._next_pid = 1000

    def run(
        self,
        argv: Sequence[str],
        *,
        env: Mapping[str, str] | None = None,
        timeout: float = 15.0,
        check: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        del timeout
        cmd = list(argv)
        self.commands.append(cmd)
        self.events.append(("run", cmd))
        if self.run_handler is not None:
            res = self.run_handler(cmd, env, check)
        else:
            res = subprocess.CompletedProcess(cmd, 0, "", "")
        if check and res.returncode != 0:
            raise subprocess.CalledProcessError(
                res.returncode, cmd, output=res.stdout, stderr=res.stderr
            )
        return res

    def spawn(
        self,
        argv: Sequence[str],
        *,
        env: Mapping[str, str] | None = None,
        stdout: Any = subprocess.DEVNULL,
        stderr: Any = subprocess.DEVNULL,
        text: bool = False,
        start_new_session: bool = False,
    ) -> FakeProcess:
        del stdout, stderr, text, start_new_session
        cmd = list(argv)
        pid = self._next_pid
        self._next_pid += 1
        self.events.append(("spawn", cmd))
        if self.spawn_handler is not None:
            proc = self.spawn_handler(cmd, env, pid)
        else:
            proc = FakeProcess(
                pid,
                cmd,
                on_terminate=lambda c=cmd: self.events.append(("terminate", c)),
            )
        self.spawned.append((cmd, dict(env) if env is not None else None, proc))
        return proc

    def which(self, name: str) -> str | None:
        return self.bins.get(name, f"/usr/bin/{name}")

    def sleep(self, seconds: float) -> None:
        self._now += max(seconds, 0.01)

    def monotonic(self) -> float:
        return self._now


def make_fake_repo(tmp: str) -> Path:
    root = Path(tmp)
    (root / "flake.nix").write_text("{}\n", encoding="utf-8")
    (root / "README.md").write_text(
        (
            "## Screenshots\n\n"
            "### macOS\n\n"
            "![old mac](https://example.com/mac.png)\n\n"
            "### NixOS\n\n"
            "![old nixos](https://example.com/nixos.png)\n\n"
            "## Resources\n\n- Link\n"
        ),
        encoding="utf-8",
    )
    return root


class ScreenshotHelpersTest(unittest.TestCase):
    def test_parse_mode_accepts_optional_refresh(self) -> None:
        self.assertEqual(us.parse_mode("2560x1440@60"), (2560, 1440, 60))
        self.assertEqual(us.parse_mode("3440x1440"), (3440, 1440, 60))
        with self.assertRaises(ValueError):
            us.parse_mode("wide")

    def test_compute_headless_position_clears_all_monitors(self) -> None:
        monitors = [
            {
                "name": "DP-3",
                "x": 1280,
                "y": 0,
                "width": 3840,
                "height": 2160,
                "scale": 1.5,
            },
            {
                "name": "DP-1",
                "x": 0,
                "y": 1440,
                "width": 5120,
                "height": 1440,
                "scale": 1,
            },
            {
                "name": "HDMI-A-1",
                "x": 5120,
                "y": 0,
                "width": 3840,
                "height": 1080,
                "scale": 1,
            },
        ]
        self.assertEqual(us.compute_headless_position(monitors), "9600x0")

    def test_build_headless_waybar_config_sanitized_and_live(self) -> None:
        raw = [
            {"output": "DP-3", "modules-right": ["group/control-center"]},
            {
                "output": "DP-1",
                "modules-right": ["group/stats", "group/control-center"],
                "hyprland/workspaces": {
                    "all-outputs": True,
                    "format-icons": {"1": "󰎤", "default": ""},
                },
                "custom/codexbar": {"exec": "real-codexbar", "interval": 300},
                "custom/github": {"exec": "real-gh", "interval": 180},
                "custom/privacy": {"exec": "real-priv", "restart-interval": 5},
                "custom/notification": {"exec": "swaync-client -swb"},
            },
        ]
        sanitized = us.build_headless_waybar_config(
            raw,
            output_name="HEADLESS-1",
            workspace_id="11",
            sanitize=True,
            demo_dbus_address="unix:path=/tmp/demo-bus",
        )[0]
        self.assertEqual(sanitized["output"], "HEADLESS-1")
        self.assertFalse(sanitized["hyprland/workspaces"]["all-outputs"])
        self.assertEqual(sanitized["hyprland/workspaces"]["format-icons"]["11"], "󰎤")
        self.assertEqual(
            sanitized["hyprland/workspaces"]["window-rewrite"][
                "class<khanelinix-showcase-nvim>"
            ],
            "",
        )
        self.assertEqual(
            sanitized["hyprland/workspaces"]["window-rewrite-group-threshold"], 4
        )
        self.assertIn("42%", sanitized["custom/codexbar"]["exec"])
        self.assertIn('"3"', sanitized["custom/github"]["exec"])
        self.assertIn('{"text":"","tooltip":""}', sanitized["custom/privacy"]["exec"])
        self.assertNotIn("restart-interval", sanitized["custom/privacy"])
        self.assertIn(
            "DBUS_SESSION_BUS_ADDRESS='unix:path=/tmp/demo-bus' swaync-client -swb",
            sanitized["custom/notification"]["exec"],
        )

        live = us.build_headless_waybar_config(
            raw,
            output_name="HEADLESS-2",
            workspace_id="12",
            sanitize=False,
            demo_dbus_address=None,
        )[0]
        self.assertEqual(live["custom/codexbar"]["exec"], "real-codexbar")
        self.assertEqual(live["custom/privacy"]["exec"], "real-priv")
        self.assertEqual(live["custom/privacy"]["restart-interval"], 5)

    def test_terminal_launcher_builds_argv_and_strips_direnv(self) -> None:
        runner = FakeRunner()
        cwd = Path("/repo")
        nvim_pane = us.PaneSpec("demo", "nvim", ("nvim", "-n", "flake.nix"))
        yazi_pane = us.PaneSpec("demo", "yazi", ("yazi", "/repo"))

        linux_kitty = us.TerminalLauncher(runner, "kitty", macos=False)
        self.assertEqual(
            linux_kitty.build_argv(nvim_pane, cwd),
            [
                "kitty",
                "--class",
                "demo",
                "--title",
                "nvim",
                "-d",
                "/repo",
                "nvim",
                "-n",
                "flake.nix",
            ],
        )

        macos_ghostty = us.TerminalLauncher(runner, "ghostty", macos=True)
        self.assertEqual(
            macos_ghostty.build_argv(yazi_pane, cwd),
            [
                "ghostty",
                "--title=yazi",
                "--working-directory=/repo",
                "-e",
                "yazi",
                "/repo",
            ],
        )

        cleaned = macos_ghostty.clean_env(
            {"PATH": "/bin", "DIRENV_DIR": "-/repo", "DIRENV_WATCHES": "abc"}
        )
        self.assertEqual(cleaned["PATH"], "/bin")
        self.assertEqual(cleaned["DIRENV_LOG_FORMAT"], "")
        self.assertNotIn("DIRENV_DIR", cleaned)
        self.assertNotIn("DIRENV_WATCHES", cleaned)

    def test_readme_updater_inserts_idempotently_and_preserves_other_platform(
        self,
    ) -> None:
        updater = us.ReadmeGalleryUpdater()
        original = (
            "## Screenshots\n\n"
            "### macOS\n\n"
            '<img width="1512" alt="image" src="https://example.com/mac.png">\n\n'
            "### NixOS\n\n"
            "![image](https://example.com/old-nixos.png)\n\n"
            "## Resources\n\n- Link\n"
        )
        linux_entries = [
            (us.LINUX_SHOTS["desktop"], "assets/screenshots/nixos-desktop.webp"),
            (
                us.LINUX_SHOTS["control-center"],
                "assets/screenshots/nixos-control-center.webp",
            ),
            (us.LINUX_SHOTS["launcher"], "assets/screenshots/nixos-launcher.webp"),
        ]
        after_linux = updater.update_text(original, "nixos", linux_entries)
        self.assertIn("https://example.com/mac.png", after_linux)
        self.assertNotIn("old-nixos.png", after_linux)
        self.assertIn("<!-- screenshots:nixos:start -->\n\n![", after_linux)
        self.assertEqual(after_linux.count("<tr>"), 1)
        self.assertEqual(after_linux.count("<td "), 2)
        self.assertIn("## Resources\n\n- Link", after_linux)

        updated_again = updater.update_text(after_linux, "nixos", linux_entries[:1])
        self.assertEqual(updated_again.count("<!-- screenshots:nixos:start -->"), 1)
        self.assertNotIn("<table>", updated_again)

        mac_entries = [
            (us.MACOS_SHOTS["desktop"], "assets/screenshots/macos-desktop.webp"),
            (us.MACOS_SHOTS["bar"], "assets/screenshots/macos-bar.webp"),
        ]
        after_mac = updater.update_text(after_linux, "macos", mac_entries)
        self.assertIn("assets/screenshots/nixos-desktop.webp", after_mac)
        self.assertIn("assets/screenshots/macos-desktop.webp", after_mac)
        self.assertIn("assets/screenshots/macos-bar.webp", after_mac)
        self.assertNotIn("example.com/mac.png", after_mac)

    def test_cli_list_and_dry_run_for_linux_and_macos(self) -> None:
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(us.main(["--list"]), 0)
        self.assertIn("control-center", out.getvalue())
        self.assertIn("macos", out.getvalue().lower())

        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            with contextlib.redirect_stdout(io.StringIO()) as out:
                rc = us.main(
                    [
                        "--root",
                        str(root),
                        "--platform",
                        "linux",
                        "--shots",
                        "desktop,control-center",
                        "--dry-run",
                    ]
                )
            self.assertEqual(rc, 0)
            self.assertIn("2560x1440@60", out.getvalue())
            self.assertIn(
                "assets/screenshots/nixos-control-center.webp", out.getvalue()
            )

            with contextlib.redirect_stdout(io.StringIO()) as out:
                rc = us.main(
                    [
                        "--root",
                        str(root),
                        "--platform",
                        "macos",
                        "--dry-run",
                    ]
                )
            self.assertEqual(rc, 0)
            self.assertIn("focused display (popup: github)", out.getvalue())
            self.assertIn("assets/screenshots/macos-bar.webp", out.getvalue())
            self.assertIn("assets/screenshots/macos-island.webp", out.getvalue())

            with self.assertRaises(ValueError):
                us.main(
                    [
                        "--root",
                        str(root),
                        "--platform",
                        "linux",
                        "--mode",
                        "not-a-mode",
                        "--dry-run",
                    ]
                )

    def test_select_shots_and_detect_platform(self) -> None:
        with self.assertRaises(ValueError):
            us.select_shots("linux", "desktop,bogus")
        with patch.object(us.platform, "system", return_value="Darwin"):
            self.assertEqual(us.detect_platform(), "macos")


class MacOSBackendTest(unittest.TestCase):
    def _make_yabai_world(
        self,
        *,
        displays: list[dict[str, Any]],
        spaces: list[dict[str, Any]],
        windows: list[dict[str, Any]] | None = None,
        popup_payload: dict[str, Any] | None = None,
        fail_on_screencapture: int | None = None,
        delegated_terminal: bool = False,
        stray_first_window_space: int | None = None,
        create_space_noop: bool = False,
    ) -> tuple[FakeRunner, dict[str, Any]]:
        state: dict[str, Any] = {
            "displays": [dict(d) for d in displays],
            "spaces": [dict(s) for s in spaces],
            "windows": (
                [dict(w) for w in windows]
                if windows is not None
                else [{"id": 50, "pid": 42, "space": 1, "title": "existing"}]
            ),
            "next_space_id": 900,
            "next_win_id": 200,
            "captures": 0,
        }
        popup_json = json.dumps(
            popup_payload
            if popup_payload is not None
            else {
                "name": "github",
                "popup": {"items": ["github.header", "github.message.2"]},
            }
        )

        def reindex_spaces() -> None:
            ordered = sorted(
                state["spaces"],
                key=lambda s: (int(s["display"]), int(s["index"])),
            )
            for idx, space in enumerate(ordered, start=1):
                space["index"] = idx
            state["spaces"] = ordered

        def on_run(
            cmd: list[str], env: Mapping[str, str] | None, check: bool
        ) -> subprocess.CompletedProcess[str]:
            del env, check
            if cmd[:4] == ["yabai", "-m", "query", "--displays"]:
                return subprocess.CompletedProcess(
                    cmd, 0, json.dumps(state["displays"]), ""
                )
            if cmd[:4] == ["yabai", "-m", "query", "--spaces"]:
                return subprocess.CompletedProcess(
                    cmd, 0, json.dumps(state["spaces"]), ""
                )
            if cmd[:4] == ["yabai", "-m", "query", "--windows"]:
                return subprocess.CompletedProcess(
                    cmd, 0, json.dumps(state["windows"]), ""
                )
            if cmd[:4] == ["yabai", "-m", "display", "--focus"]:
                target_disp = int(cmd[4])
                focused = next(
                    (d for d in state["displays"] if d.get("has-focus")), None
                )
                if focused is not None and int(focused["index"]) == target_disp:
                    return subprocess.CompletedProcess(
                        cmd, 1, "", "cannot focus an already focused display."
                    )
                for d in state["displays"]:
                    d["has-focus"] = int(d["index"]) == target_disp
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if cmd[:4] == ["yabai", "-m", "space", "--focus"]:
                target_space = int(cmd[4])
                focused = next((s for s in state["spaces"] if s.get("has-focus")), None)
                if focused is not None and int(focused["index"]) == target_space:
                    return subprocess.CompletedProcess(
                        cmd, 1, "", "cannot focus an already focused space."
                    )
                for s in state["spaces"]:
                    s["has-focus"] = int(s["index"]) == target_space
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if cmd[:4] == ["yabai", "-m", "space", "--create"]:
                if create_space_noop:
                    return subprocess.CompletedProcess(cmd, 0, "", "")
                disp = int(cmd[4])
                on_disp = [s for s in state["spaces"] if int(s["display"]) == disp]
                insert_idx = max((int(s["index"]) for s in on_disp), default=0) + 1
                state["next_space_id"] += 1
                state["spaces"].append(
                    {
                        "id": state["next_space_id"],
                        "index": insert_idx,
                        "display": disp,
                        "is-visible": False,
                        "has-focus": False,
                    }
                )
                # Shift indices for displays after disp, mirroring yabai.
                for s in state["spaces"]:
                    if int(s["display"]) > disp:
                        s["index"] = int(s["index"]) + 1
                reindex_spaces()
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if cmd[:4] == ["yabai", "-m", "space", "--destroy"]:
                idx = int(cmd[4])
                state["spaces"] = [s for s in state["spaces"] if int(s["index"]) != idx]
                reindex_spaces()
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if cmd[:2] == ["sketchybar", "--query"]:
                return subprocess.CompletedProcess(cmd, 0, popup_json, "")
            if cmd[0] == "/usr/sbin/screencapture":
                state["captures"] += 1
                if (
                    fail_on_screencapture is not None
                    and state["captures"] == fail_on_screencapture
                ):
                    return subprocess.CompletedProcess(cmd, 1, "", "capture denied")
                Path(cmd[-1]).write_bytes(b"PNG-DATA")
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if Path(cmd[0]).name == "cwebp":
                out_idx = cmd.index("-o") + 1
                Path(cmd[out_idx]).write_bytes(b"WEBP-DATA")
                return subprocess.CompletedProcess(cmd, 0, "", "")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        def on_spawn(
            cmd: list[str], env: Mapping[str, str] | None, pid: int
        ) -> FakeProcess:
            del env
            if Path(cmd[0]).name == "caffeinate":
                return FakeProcess(
                    pid,
                    cmd,
                    on_terminate=lambda c=cmd: runner.events.append(("terminate", c)),
                )
            win_id = state["next_win_id"]
            state["next_win_id"] += 1
            title = ""
            for i, arg in enumerate(cmd):
                if arg == "--title" and i + 1 < len(cmd):
                    title = cmd[i + 1]
                elif arg.startswith("--title="):
                    title = arg.split("=", 1)[1]
            focused_idx = next(
                (int(s["index"]) for s in state["spaces"] if s.get("has-focus")),
                1,
            )
            win_space = (
                stray_first_window_space
                if stray_first_window_space is not None and win_id == 200
                else focused_idx
            )
            state["windows"].append(
                {
                    "id": win_id,
                    "pid": 9999 if delegated_terminal else pid,
                    "space": win_space,
                    "title": title,
                }
            )
            return FakeProcess(
                pid,
                cmd,
                exited=delegated_terminal,
                on_terminate=lambda c=cmd: runner.events.append(("terminate", c)),
            )

        runner = FakeRunner(
            bins={
                "yabai": "/opt/homebrew/bin/yabai",
                "sketchybar": "/opt/homebrew/bin/sketchybar",
                "dynamic-island-sketchybar": "/etc/profiles/per-user/khaneliman/bin/dynamic-island-sketchybar",
                "kitty": "/opt/homebrew/bin/kitty",
                "ghostty": "/opt/homebrew/bin/ghostty",
                "cwebp": "/nix/store/bin/cwebp",
                "zsh": "/bin/zsh",
            },
            run_handler=on_run,
            spawn_handler=on_spawn,
        )
        return runner, state

    def test_yabai_focused_secondary_display_captures_frame_and_tears_down_in_order(
        self,
    ) -> None:
        displays = [
            {
                "index": 1,
                "has-focus": False,
                "frame": {"x": 0.0, "y": 0.0, "w": 2560.0, "h": 1440.0},
            },
            {
                "index": 2,
                "has-focus": True,
                "frame": {"x": 2560.0, "y": 0.0, "w": 1728.0, "h": 1117.0},
            },
        ]
        spaces = [
            {
                "id": 101,
                "index": 1,
                "display": 1,
                "is-visible": True,
                "has-focus": False,
            },
            {
                "id": 102,
                "index": 2,
                "display": 1,
                "is-visible": False,
                "has-focus": False,
            },
            {
                "id": 203,
                "index": 3,
                "display": 2,
                "is-visible": False,
                "has-focus": False,
            },
            {
                "id": 204,
                "index": 4,
                "display": 2,
                "is-visible": True,
                "has-focus": True,
            },
        ]
        runner, state = self._make_yabai_world(
            displays=displays, spaces=spaces, stray_first_window_space=1
        )

        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="macos",
                shots=us.select_shots("macos", None),
                terminal="kitty",
                image_format="webp",
                output_dir=root / "assets/screenshots",
                settle_secs=0.0,
                macos=us.MacOSOptions(display=None, popup_item="github"),
            )
            backend = us.MacOSBackend(
                config, runner, env={"PATH": "/bin", "DIRENV_DIR": "-/repo"}
            )
            session = us.ScreenshotSession(
                config,
                backend,
                runner,
                us.ImageOptimizer(runner),
                us.ReadmeGalleryUpdater(),
            )
            captured = session.execute()

            self.assertEqual(
                [s.name for s, _ in captured], ["desktop", "bar", "island"]
            )
            self.assertTrue((root / "assets/screenshots/macos-desktop.webp").is_file())
            self.assertTrue((root / "assets/screenshots/macos-bar.webp").is_file())
            self.assertTrue((root / "assets/screenshots/macos-island.webp").is_file())
            readme = (root / "README.md").read_text(encoding="utf-8")
            self.assertIn("<!-- screenshots:macos:start -->", readme)
            self.assertIn("assets/screenshots/macos-desktop.webp", readme)
            self.assertIn("assets/screenshots/macos-island.webp", readme)
            self.assertIn("<table>", readme)
            self.assertIn("https://example.com/nixos.png", readme)

        # Focused display 2 already focused (so no redundant display --focus 2);
        # space 5 created on display 2 with BSP layout.
        self.assertNotIn(["yabai", "-m", "display", "--focus", "2"], runner.commands)
        self.assertIn(["yabai", "-m", "space", "--create", "2"], runner.commands)
        self.assertIn(["yabai", "-m", "space", "--focus", "5"], runner.commands)
        self.assertIn(
            ["yabai", "-m", "config", "--space", "5", "layout", "bsp"],
            runner.commands,
        )

        # Stray first pane (win 200) moved to showcase space 5; pane 2 (win 201) focused
        # before pane 3; pane 1 (win 200) focused before capture.
        self.assertIn(["yabai", "-m", "window", "200", "--space", "5"], runner.commands)
        self.assertIn(["yabai", "-m", "window", "--focus", "201"], runner.commands)
        self.assertIn(["yabai", "-m", "window", "--focus", "200"], runner.commands)

        # DIRENV stripped from spawned terminal environments; caffeinate keeps display awake.
        term_spawns = [
            (cmd, spawn_env, proc)
            for cmd, spawn_env, proc in runner.spawned
            if Path(cmd[0]).name != "caffeinate"
        ]
        caff_spawns = [
            (cmd, proc)
            for cmd, _, proc in runner.spawned
            if Path(cmd[0]).name == "caffeinate"
        ]
        self.assertEqual(len(caff_spawns), 1)
        self.assertTrue(caff_spawns[0][1].terminated)
        self.assertEqual(len(term_spawns), 3)
        for _, spawn_env, _ in term_spawns:
            self.assertIsNotNone(spawn_env)
            assert spawn_env is not None
            self.assertNotIn("DIRENV_DIR", spawn_env)
            self.assertEqual(spawn_env["DIRENV_LOG_FORMAT"], "")

        # Exact display frame captured with -R (no -D index mismatch).
        capture_cmds = [c for c in runner.commands if c[0] == "/usr/sbin/screencapture"]
        self.assertEqual(len(capture_cmds), 3)
        for cmd in capture_cmds:
            self.assertIn("-R", cmd)
            self.assertIn("2560,0,1728,1117", cmd)
            self.assertNotIn("-D", cmd)

        # SketchyBar popup opened then closed; Dynamic Island triggered for island shot.
        self.assertIn(
            ["sketchybar", "--set", "github", "popup.drawing=on"], runner.commands
        )
        self.assertIn(
            ["sketchybar", "--set", "github", "popup.drawing=off"], runner.commands
        )
        self.assertIn(
            [
                "dynamic-island-sketchybar",
                "--trigger",
                "github_notification",
                "COUNT=1",
                "REPO=khanelinix",
                "TITLE=chore(flake): lock update",
            ],
            runner.commands,
        )

        # Teardown order: terminals terminated BEFORE space focus restore & destroy,
        # and caffeinate terminates after yabai restore completes.
        term_indices = [
            i
            for i, (kind, payload) in enumerate(runner.events)
            if kind == "terminate" and Path(payload[0]).name != "caffeinate"
        ]
        caff_term_idx = next(
            i
            for i, (kind, payload) in enumerate(runner.events)
            if kind == "terminate" and Path(payload[0]).name == "caffeinate"
        )
        destroy_idx = runner.events.index(
            ("run", ["yabai", "-m", "space", "--destroy", "5"])
        )
        restore_idx = runner.events.index(
            ("run", ["yabai", "-m", "space", "--focus", "4"])
        )
        self.assertEqual(len(term_indices), 3)
        self.assertLess(max(term_indices), restore_idx)
        self.assertLess(restore_idx, destroy_idx)
        self.assertLess(destroy_idx, caff_term_idx)
        # Showcase space removed from simulated state.
        self.assertEqual([s["id"] for s in state["spaces"]], [101, 102, 203, 204])

    def test_yabai_reuses_empty_space_when_create_is_unavailable(self) -> None:
        displays = [
            {
                "index": 1,
                "has-focus": True,
                "frame": {"x": 0.0, "y": 0.0, "w": 1728.0, "h": 1117.0},
            }
        ]
        spaces = [
            {
                "id": 3,
                "index": 1,
                "display": 1,
                "label": "main",
                "type": "bsp",
                "windows": [10, 8643],
                "is-visible": False,
                "has-focus": False,
            },
            {
                "id": 5,
                "index": 2,
                "display": 1,
                "label": "code",
                "type": "bsp",
                "windows": [11, 8643],
                "is-visible": True,
                "has-focus": True,
            },
            {
                "id": 289,
                "index": 3,
                "display": 1,
                "label": "",
                "type": "stack",
                "windows": [8643],
                "is-visible": False,
                "has-focus": False,
            },
        ]
        windows = [
            {"id": 10, "pid": 10, "space": 1, "is-sticky": False, "is-hidden": False},
            {"id": 11, "pid": 11, "space": 2, "is-sticky": False, "is-hidden": False},
            {
                "id": 8643,
                "pid": 99,
                "space": 3,
                "app": "Skydive",
                "is-sticky": True,
                "is-floating": True,
                "is-hidden": False,
            },
        ]
        runner, state = self._make_yabai_world(
            displays=displays,
            spaces=spaces,
            windows=windows,
            create_space_noop=True,
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="macos",
                shots=us.select_shots("macos", "desktop"),
                terminal="kitty",
                image_format="png",
                output_dir=root / "out",
                settle_secs=0.0,
                update_readme=False,
            )
            backend = us.MacOSBackend(config, runner, env={})
            us.ScreenshotSession(
                config,
                backend,
                runner,
                us.ImageOptimizer(runner),
                us.ReadmeGalleryUpdater(),
            ).execute()

        # Reused unlabeled empty space 3 (sticky window 8643 ignored), forced bsp,
        # restored stack layout and original space 2, and did NOT destroy space 3.
        self.assertIn(["yabai", "-m", "space", "--focus", "3"], runner.commands)
        self.assertIn(
            ["yabai", "-m", "config", "--space", "3", "layout", "bsp"], runner.commands
        )
        self.assertIn(
            ["yabai", "-m", "config", "--space", "3", "layout", "stack"],
            runner.commands,
        )
        self.assertIn(["yabai", "-m", "space", "--focus", "2"], runner.commands)
        self.assertFalse(
            any(c[:4] == ["yabai", "-m", "space", "--destroy"] for c in runner.commands)
        )
        # Sticky floating overlay faded out during capture and restored on teardown.
        self.assertIn(
            ["yabai", "-m", "window", "8643", "--opacity", "0.001"], runner.commands
        )
        self.assertIn(
            ["yabai", "-m", "window", "8643", "--opacity", "0.0"], runner.commands
        )
        self.assertEqual([s["id"] for s in state["spaces"]], [3, 5, 289])

    def test_yabai_cross_display_handles_space_index_shift_and_wallpaper(self) -> None:
        displays = [
            {
                "index": 1,
                "has-focus": False,
                "frame": {"x": 0.0, "y": 0.0, "w": 2560.0, "h": 1440.0},
            },
            {
                "index": 2,
                "has-focus": True,
                "frame": {"x": 2560.0, "y": 0.0, "w": 1728.0, "h": 1117.0},
            },
        ]
        # Display 1 has spaces 1..3 (visible: id=102, index 2).
        # Display 2 has spaces 4..5 (focused: id=204, index 4).
        # Creating a space on Display 1 inserts space 4 (id=901) and shifts id=204 to index 5!
        spaces = [
            {
                "id": 101,
                "index": 1,
                "display": 1,
                "is-visible": False,
                "has-focus": False,
            },
            {
                "id": 102,
                "index": 2,
                "display": 1,
                "is-visible": True,
                "has-focus": False,
            },
            {
                "id": 103,
                "index": 3,
                "display": 1,
                "is-visible": False,
                "has-focus": False,
            },
            {
                "id": 204,
                "index": 4,
                "display": 2,
                "is-visible": True,
                "has-focus": True,
            },
            {
                "id": 205,
                "index": 5,
                "display": 2,
                "is-visible": False,
                "has-focus": False,
            },
        ]
        runner, state = self._make_yabai_world(displays=displays, spaces=spaces)

        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            wp = root / "wall.png"
            wp.write_bytes(b"WP")
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="macos",
                shots=us.select_shots("macos", "desktop"),
                terminal="kitty",
                image_format="png",
                output_dir=root / "out",
                settle_secs=0.0,
                update_readme=False,
                wallpaper=str(wp),
                macos=us.MacOSOptions(display=1),
            )
            backend = us.MacOSBackend(config, runner, env={})
            session = us.ScreenshotSession(
                config,
                backend,
                runner,
                us.ImageOptimizer(runner),
                us.ReadmeGalleryUpdater(),
            )
            session.execute()

        # Switched focus from display 2 to display 1, created space 4, set wallpaper via osascript.
        self.assertIn(["yabai", "-m", "display", "--focus", "1"], runner.commands)
        self.assertIn(["yabai", "-m", "space", "--create", "1"], runner.commands)
        self.assertIn(["yabai", "-m", "space", "--focus", "4"], runner.commands)
        self.assertTrue(
            any(
                c[0] == "osascript" and str(wp.resolve()) in c[2]
                for c in runner.commands
            )
        )

        # Teardown restores display 1 space 2, destroys showcase space 4 (shifting id=204
        # back to index 4), then focuses display 2 and space 4.
        teardown_cmds = runner.commands[
            runner.commands.index(["yabai", "-m", "space", "--focus", "2"]) :
        ]
        self.assertEqual(
            [c for c in teardown_cmds if c[0] == "yabai" and c[2] != "query"],
            [
                ["yabai", "-m", "space", "--focus", "2"],
                ["yabai", "-m", "space", "--destroy", "4"],
                ["yabai", "-m", "display", "--focus", "2"],
                ["yabai", "-m", "space", "--focus", "4"],
            ],
        )
        self.assertEqual([s["id"] for s in state["spaces"]], [101, 102, 103, 204, 205])

    def test_yabai_delegated_terminal_closes_windows_via_yabai(self) -> None:
        displays = [
            {
                "index": 1,
                "has-focus": True,
                "frame": {"x": 0, "y": 0, "w": 1512, "h": 982},
            }
        ]
        spaces = [
            {"id": 101, "index": 1, "display": 1, "is-visible": True, "has-focus": True}
        ]
        runner, _ = self._make_yabai_world(
            displays=displays, spaces=spaces, delegated_terminal=True
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="macos",
                shots=us.select_shots("macos", "desktop"),
                terminal="ghostty",
                image_format="png",
                output_dir=root / "out",
                settle_secs=0.0,
                update_readme=False,
            )
            backend = us.MacOSBackend(config, runner, env={})
            us.ScreenshotSession(
                config,
                backend,
                runner,
                us.ImageOptimizer(runner),
                us.ReadmeGalleryUpdater(),
            ).execute()

        close_cmds = [
            c for c in runner.commands if c[:4] == ["yabai", "-m", "window", "--close"]
        ]
        self.assertEqual(len(close_cmds), 3)

    def test_sketchybar_preflight_rejects_lazy_popup_before_touching_yabai(
        self,
    ) -> None:
        displays = [{"index": 1, "has-focus": True}]
        spaces = [
            {"id": 101, "index": 1, "display": 1, "is-visible": True, "has-focus": True}
        ]
        runner, _ = self._make_yabai_world(
            displays=displays,
            spaces=spaces,
            popup_payload={"name": "volume_icon", "popup": {"items": []}},
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="macos",
                shots=us.select_shots("macos", "bar"),
                terminal="kitty",
                image_format="webp",
                output_dir=root / "out",
                settle_secs=0.0,
                macos=us.MacOSOptions(popup_item="volume_icon"),
            )
            backend = us.MacOSBackend(config, runner, env={})
            session = us.ScreenshotSession(
                config,
                backend,
                runner,
                us.ImageOptimizer(runner),
                us.ReadmeGalleryUpdater(),
            )
            with self.assertRaises(RuntimeError) as ctx:
                session.execute()
            self.assertIn("no pre-populated popup items", str(ctx.exception))
            self.assertIn("battery", str(ctx.exception))

        # Preflight failed before yabai created any space!
        self.assertFalse(any(c[0] == "yabai" for c in runner.commands))

        # Missing SketchyBar item also fails cleanly.
        missing_runner = FakeRunner(
            bins={"sketchybar": "/opt/homebrew/bin/sketchybar"},
            run_handler=lambda cmd, env, check: subprocess.CompletedProcess(
                cmd, 1, "", "not found"
            ),
        )
        with self.assertRaises(RuntimeError) as missing_ctx:
            us.SketchyBarPopup(missing_runner).validate_item("ghost_item")
        self.assertIn("was not found", str(missing_ctx.exception))

        # Missing dynamic-island-sketchybar fails preflight before touching yabai.
        no_island_runner = FakeRunner(
            bins={"dynamic-island-sketchybar": None, "kitty": "/opt/homebrew/bin/kitty"}
        )
        with self.assertRaises(RuntimeError) as island_ctx:
            us.DynamicIslandOverlay(no_island_runner).preflight()
        self.assertIn("dynamic-island-sketchybar", str(island_ctx.exception))

        # Unknown --macos-display reports available displays.
        unknown_disp_runner, _ = self._make_yabai_world(
            displays=[{"index": 1, "has-focus": True}],
            spaces=[
                {
                    "id": 101,
                    "index": 1,
                    "display": 1,
                    "is-visible": True,
                    "has-focus": True,
                }
            ],
        )
        with (
            contextlib.ExitStack() as stack,
            self.assertRaises(RuntimeError) as disp_ctx,
        ):
            us.YabaiSpaceManager(unknown_disp_runner).prepare_space(stack, 9, None)
        self.assertIn("available: 1", str(disp_ctx.exception))

    def test_macos_capture_error_closes_popup_and_destroys_space(self) -> None:
        displays = [
            {
                "index": 1,
                "has-focus": True,
                "frame": {"x": 0, "y": 0, "w": 1512, "h": 982},
            }
        ]
        spaces = [
            {"id": 101, "index": 1, "display": 1, "is-visible": True, "has-focus": True}
        ]
        runner, _ = self._make_yabai_world(
            displays=displays, spaces=spaces, fail_on_screencapture=1
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="macos",
                shots=us.select_shots("macos", "bar"),
                terminal="kitty",
                image_format="png",
                output_dir=root / "out",
                settle_secs=0.0,
                update_readme=False,
            )
            backend = us.MacOSBackend(config, runner, env={})
            session = us.ScreenshotSession(
                config,
                backend,
                runner,
                us.ImageOptimizer(runner),
                us.ReadmeGalleryUpdater(),
            )
            with self.assertRaises(subprocess.CalledProcessError):
                session.execute()

        self.assertIn(
            ["sketchybar", "--set", "github", "popup.drawing=off"], runner.commands
        )
        self.assertIn(["yabai", "-m", "space", "--destroy", "2"], runner.commands)

    def test_detect_macos_wm_selects_aerospace_and_fallback(self) -> None:
        def aero_run(
            cmd: list[str], env: Mapping[str, str] | None, check: bool
        ) -> subprocess.CompletedProcess[str]:
            del env, check
            if cmd == ["aerospace", "list-workspaces", "--focused"]:
                return subprocess.CompletedProcess(cmd, 0, "dev\n", "")
            if cmd[:3] == ["aerospace", "list-monitors", "--focused"]:
                return subprocess.CompletedProcess(cmd, 0, "2\n", "")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        aero_runner = FakeRunner(
            bins={"yabai": None, "aerospace": "/opt/homebrew/bin/aerospace"},
            run_handler=aero_run,
        )
        wm = us.detect_macos_wm(aero_runner)
        self.assertIsInstance(wm, us.AeroSpaceManager)
        with contextlib.ExitStack() as stack:
            target = wm.prepare_space(stack, None, None)
            self.assertEqual(target, us.MacOSCaptureTarget(display_index=2, frame=None))
        self.assertIn(["aerospace", "workspace", "showcase"], aero_runner.commands)
        self.assertIn(["aerospace", "workspace", "dev"], aero_runner.commands)

        fallback_runner = FakeRunner(bins={"yabai": None, "aerospace": None})
        fallback_wm = us.detect_macos_wm(fallback_runner)
        self.assertIsInstance(fallback_wm, us.FallbackMacOSManager)
        with contextlib.ExitStack() as stack:
            self.assertEqual(
                fallback_wm.prepare_space(stack, 3, None),
                us.MacOSCaptureTarget(display_index=3, frame=None),
            )


class LinuxBackendTest(unittest.TestCase):
    def _make_hypr_world(
        self,
        *,
        fail_on_grim_shot: int | None = None,
        extra_bins: Mapping[str, str | None] | None = None,
    ) -> tuple[FakeRunner, dict[str, Any]]:
        state: dict[str, Any] = {
            "monitors": [
                {
                    "name": "DP-1",
                    "x": 0,
                    "y": 0,
                    "width": 5120,
                    "height": 1440,
                    "scale": 1.0,
                    "focused": True,
                    "activeWorkspace": {"name": "1"},
                }
            ],
            "clients": [],
            "layers": {},
            "grims": 0,
        }

        def on_run(
            cmd: list[str], env: Mapping[str, str] | None, check: bool
        ) -> subprocess.CompletedProcess[str]:
            del env, check
            if cmd == ["hyprctl", "-j", "monitors"]:
                return subprocess.CompletedProcess(
                    cmd, 0, json.dumps(state["monitors"]), ""
                )
            if cmd == ["hyprctl", "-j", "clients"]:
                return subprocess.CompletedProcess(
                    cmd, 0, json.dumps(state["clients"]), ""
                )
            if cmd == ["hyprctl", "-j", "layers"]:
                return subprocess.CompletedProcess(
                    cmd, 0, json.dumps(state["layers"]), ""
                )
            if cmd == ["hyprctl", "output", "create", "headless"]:
                state["monitors"].append(
                    {
                        "name": "HEADLESS-1",
                        "x": 0,
                        "y": 0,
                        "width": 1920,
                        "height": 1080,
                        "scale": 1.0,
                        "focused": False,
                        "activeWorkspace": {"name": "11"},
                    }
                )
                return subprocess.CompletedProcess(cmd, 0, "ok", "")
            if cmd == ["hyprctl", "output", "remove", "HEADLESS-1"]:
                state["monitors"] = [
                    m for m in state["monitors"] if m["name"] != "HEADLESS-1"
                ]
                return subprocess.CompletedProcess(cmd, 0, "ok", "")
            if cmd[:2] == ["hyprctl", "eval"]:
                expr = cmd[2]
                if "hl.monitor(" in expr:
                    for mon in state["monitors"]:
                        if mon["name"] == "HEADLESS-1":
                            mon["width"] = 2560
                            mon["height"] = 1440
                return subprocess.CompletedProcess(cmd, 0, "ok", "")
            if cmd == ["hyprctl", "hyprpaper", "listactive"]:
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if cmd[:3] == ["swaync-client", "-sw", "-op"]:
                state["layers"].setdefault("HEADLESS-1", {"levels": {}})["levels"][
                    "3"
                ] = [{"namespace": "swaync-control-center"}]
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if cmd[:2] == ["vicinae", "open"]:
                state["layers"].setdefault("HEADLESS-1", {"levels": {}})["levels"][
                    "3"
                ] = [{"namespace": "vicinae"}]
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if cmd[0] == "grim":
                state["grims"] += 1
                if (
                    fail_on_grim_shot is not None
                    and state["grims"] == fail_on_grim_shot
                ):
                    return subprocess.CompletedProcess(cmd, 1, "", "grim failed")
                Path(cmd[-1]).write_bytes(b"PNG-DATA")
                return subprocess.CompletedProcess(cmd, 0, "", "")
            if Path(cmd[0]).name == "cwebp":
                out_idx = cmd.index("-o") + 1
                Path(cmd[out_idx]).write_bytes(b"WEBP-DATA")
                return subprocess.CompletedProcess(cmd, 0, "", "")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        def on_spawn(
            cmd: list[str], env: Mapping[str, str] | None, pid: int
        ) -> FakeProcess:
            del env
            stdout_text = ""
            if cmd[0] == "dbus-daemon":
                stdout_text = "unix:path=/tmp/fake-demo-dbus\n"
            elif cmd[0] == "waybar":
                state["layers"].setdefault("HEADLESS-1", {"levels": {}})["levels"][
                    "2"
                ] = [{"namespace": "waybar"}]
            elif cmd[0] == "kitty" and "--class" in cmd:
                cls = cmd[cmd.index("--class") + 1]
                idx = len(state["clients"])
                # Put first pane on stray workspace 1 to test move_window.
                ws = "1" if idx == 0 else "11"
                state["clients"].append(
                    {
                        "class": cls,
                        "address": f"0x{100 + idx}",
                        "workspace": {"name": ws},
                    }
                )
            return FakeProcess(
                pid,
                cmd,
                stdout_text=stdout_text,
                on_terminate=lambda c=cmd: runner.events.append(("terminate", c)),
            )

        bins: dict[str, str | None] = {
            "grim": "/nix/store/bin/grim",
            "kitty": "/nix/store/bin/kitty",
            "waybar": "/nix/store/bin/waybar",
            "dbus-daemon": "/nix/store/bin/dbus-daemon",
            "swaync": "/nix/store/bin/swaync",
            "swaync-client": "/nix/store/bin/swaync-client",
            "notify-send": "/nix/store/bin/notify-send",
            "vicinae": "/nix/store/bin/vicinae",
            "cwebp": "/nix/store/bin/cwebp",
            "zsh": "/bin/zsh",
        }
        if extra_bins:
            bins.update(extra_bins)

        runner = FakeRunner(bins=bins, run_handler=on_run, spawn_handler=on_spawn)
        return runner, state

    def test_hyprland_full_session_stages_captures_and_cleans_up(self) -> None:
        runner, state = self._make_hypr_world()
        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            wb_cfg = root / "waybar.json"
            wb_css = root / "waybar.css"
            wb_cfg.write_text(
                json.dumps([{"output": "DP-1", "modules-right": ["group/stats"]}]),
                encoding="utf-8",
            )
            wb_css.write_text("window#waybar {}\n", encoding="utf-8")
            wp = root / "wp.png"
            wp.write_bytes(b"WP")

            config = us.CaptureConfig(
                repo_root=root,
                platform_name="linux",
                shots=us.select_shots("linux", None),
                terminal="kitty",
                image_format="webp",
                output_dir=root / "assets/screenshots",
                settle_secs=0.0,
                wallpaper=str(wp),
                linux=us.LinuxOptions(
                    waybar_config=wb_cfg,
                    waybar_style=wb_css,
                    launcher_query="neovim",
                ),
            )
            backend = us.HyprlandBackend(
                config,
                runner,
                env={
                    "HYPRLAND_INSTANCE_SIGNATURE": "sig",
                    "WAYLAND_DISPLAY": "wayland-1",
                },
            )
            captured = us.ScreenshotSession(
                config,
                backend,
                runner,
                us.ImageOptimizer(runner),
                us.ReadmeGalleryUpdater(),
            ).execute()

            self.assertEqual(
                [s.name for s, _ in captured], ["desktop", "control-center", "launcher"]
            )
            readme = (root / "README.md").read_text(encoding="utf-8")
            self.assertIn("<!-- screenshots:nixos:start -->", readme)
            self.assertIn("assets/screenshots/nixos-launcher.webp", readme)
            self.assertIn("https://example.com/mac.png", readme)

        self.assertIn(["vicinae", "open", "-q", "neovim"], runner.commands)
        self.assertIn(["vicinae", "close"], runner.commands)
        self.assertIn(["swaync-client", "-sw", "-op"], runner.commands)
        self.assertIn(["swaync-client", "-sw", "-cp"], runner.commands)
        self.assertIn(["hyprctl", "output", "remove", "HEADLESS-1"], runner.commands)
        self.assertEqual([m["name"] for m in state["monitors"]], ["DP-1"])
        # All spawned processes (dbus-daemon, swaync, waybar, 3 terminals) terminated.
        self.assertTrue(all(proc.terminated for _, _, proc in runner.spawned))

    def test_linux_preflight_blocks_missing_cwebp_and_grim_error_cleans_up(
        self,
    ) -> None:
        no_cwebp_runner, _ = self._make_hypr_world(extra_bins={"cwebp": None})
        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="linux",
                shots=us.select_shots("linux", "desktop"),
                terminal="kitty",
                image_format="webp",
                output_dir=root / "out",
                settle_secs=0.0,
            )
            backend = us.HyprlandBackend(
                config,
                no_cwebp_runner,
                env={"HYPRLAND_INSTANCE_SIGNATURE": "sig"},
            )
            with self.assertRaises(RuntimeError) as ctx:
                us.ScreenshotSession(
                    config,
                    backend,
                    no_cwebp_runner,
                    us.ImageOptimizer(no_cwebp_runner),
                    us.ReadmeGalleryUpdater(),
                ).execute()
            self.assertIn("cwebp", str(ctx.exception))
        self.assertEqual(no_cwebp_runner.commands, [])

        # Failure during launcher shot still closes Vicinae and removes HEADLESS-1.
        fail_runner, state = self._make_hypr_world(fail_on_grim_shot=1)
        with tempfile.TemporaryDirectory() as tmp:
            root = make_fake_repo(tmp)
            config = us.CaptureConfig(
                repo_root=root,
                platform_name="linux",
                shots=us.select_shots("linux", "launcher"),
                terminal="kitty",
                image_format="png",
                output_dir=root / "out",
                settle_secs=0.0,
                update_readme=False,
                linux=us.LinuxOptions(
                    waybar_config=root / "missing.json",
                    waybar_style=root / "missing.css",
                ),
            )
            backend = us.HyprlandBackend(
                config,
                fail_runner,
                env={"HYPRLAND_INSTANCE_SIGNATURE": "sig"},
            )
            with self.assertRaises(subprocess.CalledProcessError):
                us.ScreenshotSession(
                    config,
                    backend,
                    fail_runner,
                    us.ImageOptimizer(fail_runner),
                    us.ReadmeGalleryUpdater(),
                ).execute()
        self.assertIn(["vicinae", "close"], fail_runner.commands)
        self.assertIn(
            ["hyprctl", "output", "remove", "HEADLESS-1"], fail_runner.commands
        )
        self.assertEqual([m["name"] for m in state["monitors"]], ["DP-1"])
        self.assertTrue(all(proc.terminated for _, _, proc in fail_runner.spawned))


if __name__ == "__main__":
    unittest.main()
