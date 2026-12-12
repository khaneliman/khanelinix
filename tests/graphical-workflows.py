"""Offline workflow checks. Run with --root TREE --scratch IGNORED_DIR --lua LUA."""

import argparse
import contextlib
import errno
import importlib.util
import io
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
parser.add_argument("--scratch", type=Path, required=True)
parser.add_argument("--lua", required=True)
args = parser.parse_args()
root = args.root.resolve()
scratch = args.scratch.resolve()
scratch.mkdir(parents=True, exist_ok=True)
rofi = root / "modules/home/programs/graphical/launchers/rofi/config/spotlight"
bar = root / "modules/home/programs/graphical/bars/sketchybar"


class Workflows(unittest.TestCase):
    def test_accessibility_tcc_cleanup(self):
        spec = importlib.util.spec_from_file_location(
            "accessibility_cleanup",
            root / "modules/darwin/system/tcc/accessibility-cleanup.py",
        )
        cleanup = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cleanup)

        with tempfile.TemporaryDirectory(dir=scratch) as case:
            database = Path(case) / "TCC.db"
            stale = str(Path(case) / "removed-binary")
            current = str(Path(case) / "current-binary")
            Path(current).touch()
            grants = sorted([(stale, None), (current, b"requirement")])
            with (
                patch.object(cleanup, "DB_PATH", str(database)),
                patch.dict(
                    os.environ,
                    KHANELINIX_TCC_STABLE_CLIENTS=json.dumps([stale, current]),
                ),
                contextlib.redirect_stdout(io.StringIO()) as output,
                contextlib.redirect_stderr(io.StringIO()) as warnings,
            ):
                cleanup.main()
                self.assertIn("system TCC database is missing", output.getvalue())
                self.assertFalse(database.exists())

                with contextlib.closing(sqlite3.connect(database)) as connection:
                    with connection:
                        connection.execute(
                            "create table access(service, client_type, client, csreq)"
                        )
                        connection.executemany(
                            "insert into access values (?, 1, ?, ?)",
                            [(cleanup.SERVICE, *grant) for grant in grants],
                        )

                    codesign = subprocess.CompletedProcess(
                        [], 1, stderr=b"test codesign failure"
                    )
                    with patch.object(cleanup.subprocess, "run", return_value=codesign):
                        with patch.object(
                            cleanup,
                            "open",
                            create=True,
                            side_effect=PermissionError(
                                errno.EPERM, "Operation not permitted"
                            ),
                        ):
                            cleanup.main()
                        self.assertIn("Operation not permitted", warnings.getvalue())

                        readonly = sqlite3.connect(
                            database.as_uri() + "?mode=ro", uri=True
                        )
                        with patch.object(
                            cleanup.sqlite3, "connect", return_value=readonly
                        ):
                            cleanup.main()
                        self.assertIn(
                            "attempt to write a readonly database", warnings.getvalue()
                        )

                        # A concurrent reader allows the deletes but blocks commit.
                        connection.execute("begin")
                        connection.execute("select * from access").fetchall()
                        cleanup.main()
                        connection.rollback()
                        self.assertIn("database is locked", warnings.getvalue())
                        self.assertNotIn("Pruned", output.getvalue())
                        self.assertEqual(
                            connection.execute(
                                "select client, csreq from access order by client"
                            ).fetchall(),
                            grants,
                        )

                        cleanup.main()
                        self.assertIn(
                            "Pruned 1 stale Accessibility TCC", output.getvalue()
                        )
                        self.assertIn("test codesign failure", warnings.getvalue())
                        self.assertEqual(
                            connection.execute(
                                "select client, csreq from access"
                            ).fetchall(),
                            [(current, b"requirement")],
                        )

                    connection.execute("drop table access")
                    with self.assertRaisesRegex(
                        sqlite3.OperationalError, "no such table"
                    ):
                        cleanup.main()

    def test_lua_callbacks(self):
        subprocess.run(
            [args.lua, str(root / "tests/graphical-workflows.lua"), str(root)],
            check=True,
        )

    def test_sketchybar_usage(self):
        entries = [
            {
                "provider": "codex",
                "account": "private",
                "usage": {
                    "primary": {"usedPercent": 0},
                    "secondary": {
                        "usedPercent": 75,
                        "resetsAt": "2030-03-12T08:00:00Z",
                    },
                    "extraRateWindows": [
                        {"usageKnown": False, "window": {"usedPercent": 100}}
                    ],
                },
            },
            {"provider": "codex", "account": "other", "error": {"message": "private"}},
            {"provider": "claude", "error": {"message": "private"}},
            {
                "provider": "antigravity",
                "source": "offline",
                "usage": {"primary": {"usedPercent": 0}},
            },
        ]
        output = subprocess.check_output(
            [sys.executable, "-BP", bar / "codexbar.py"],
            env=os.environ
            | {"PYTHONPATH": str(root / "packages/codexbar-waybar"), "TZ": "UTC"},
            input=json.dumps(entries),
            text=True,
        )
        self.assertNotIn("private", output)
        codex, other, claude, offline = json.loads(output)
        self.assertNotEqual(codex["key"], other["key"])
        self.assertEqual(codex["used"], 75)
        self.assertEqual(codex["rows"][0]["value"], "100% left")
        self.assertEqual(codex["rows"][1]["title"], "Weekly")
        self.assertIn("8:00 AM", codex["rows"][1]["reset"])
        for unavailable in (other, claude, offline):
            self.assertNotIn("used", unavailable)

    def test_media_stats_and_unicode(self):
        case = scratch / "sketchybar-callbacks"
        helpers = case / "helpers"
        helpers.mkdir(parents=True, exist_ok=True)
        # Render the fallback colors without evaluating the Darwin package setup.
        expression = f"""let
          root = builtins.toPath {json.dumps(str(root))};
          flake = builtins.getFlake {json.dumps("git+" + root.as_uri())};
          lib = flake.inputs.nixpkgs.lib;
          theme = import (root + "/modules/home/theme/stylix") {{
            inherit lib;
            config = {{}};
            pkgs = {{}};
            inputs = {{}};
          }};
          module = import (builtins.toPath {json.dumps(str(bar))}) {{
            lib = lib // {{
              mkIf = condition: value: if condition then value else {{}};
              mkDefault = value: value;
            }};
            pkgs = {{}};
            config.khanelinix = {{
              programs.graphical.bars.sketchybar.enable = true;
              theme.active = theme.options.khanelinix.theme.active.default;
            }};
          }};
        in module.config.xdg.configFile."sketchybar/helpers/colors.lua".text"""
        colors = subprocess.check_output(
            ["nix", "eval", "--offline", "--impure", "--raw", "--expr", expression],
            text=True,
        )
        (helpers / "colors.lua").write_text(colors)
        island = bar / "dynamic-island-sketchybar"
        config_dir = case / "home/.config/dynamic-island-sketchybar"
        config_dir.mkdir(parents=True, exist_ok=True)
        lua_dir = config_dir / "lua"
        if not lua_dir.exists():
            lua_dir.symlink_to(island / "lua", target_is_directory=True)
        (config_dir / "config.lua").write_text(
            "local cfg = dofile(" + repr(str(island / "config.lua")) + ")\n"
            "for name in pairs(cfg.enabled) do cfg.enabled[name] = false end\n"
            "cfg.enabled.clipboard = true\n"
            "cfg.enabled.cpu_panic = TEST_CPU_ENABLED or false\n"
            "cfg.enabled.github = TEST_CPU_ENABLED or false\n"
            "cfg.enabled.music = TEST_MUSIC_ENABLED or false\n"
            "cfg.enabled.volume = TEST_METER_ENABLED or false\n"
            "cfg.enabled.brightness = TEST_METER_ENABLED or false\n"
            "cfg.islands.clipboard.maxPreviewLength = TEST_PREVIEW_LIMIT\n"
            "return cfg\n"
        )
        for scenario in [
            "media",
            "stats",
            "helper",
            "clipboard",
            "cpu",
            "cpu_music",
            "meter",
        ]:
            with self.subTest(scenario=scenario):
                subprocess.run(
                    [
                        args.lua,
                        str(root / "tests/graphical-workflows-state.lua"),
                        str(root),
                        scenario,
                        str(case),
                    ],
                    env=os.environ
                    | {"HOME": str(case / "home"), "SKETCHYBAR_LOG_LEVEL": "off"},
                    check=True,
                )

    def test_web_main(self):
        spec = importlib.util.spec_from_file_location(
            "web_search", rofi / "web-search.py"
        )
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        for query, expected in [("! hello!", "hello!"), ("!!bang!", "!bang!")]:
            output = io.StringIO()
            with (
                patch.object(sys, "argv", ["web-search.py", query]),
                patch.object(
                    module, "fetch_suggestions", return_value=["a &amp; b"]
                ) as fetch,
                contextlib.redirect_stdout(output),
            ):
                module.main()
            fetch.assert_called_once_with(expected)
            self.assertIn(
                ":wb a & b\0icon\x1f" + str(rofi / "icons/google.svg"),
                output.getvalue(),
            )
        with (
            patch.object(sys, "argv", ["web-search.py", "hello!"]),
            patch.object(module.sp, "Popen") as browser,
        ):
            module.main()
        self.assertEqual(
            browser.call_args.args[0][-1], "https://www.google.com/search?q=hello%21"
        )
        self.assertFalse(browser.call_args.kwargs["shell"])

    def test_rofi_shell(self):
        case = scratch / "rofi fixture with spaces"
        if case.exists():
            shutil.rmtree(case)
        script_dir = case / "store config"
        script_dir.mkdir(parents=True)
        script = script_dir / "rofi-spotlight.sh"
        # Only relocate transient files to scratch; execute the actual shell logic.
        script.write_text(
            (rofi / script.name)
            .read_text()
            .replace('TMP_DIR="/tmp/rofi/${USER}/"', 'TMP_DIR="${TEST_RUNTIME}/"')
        )
        work = case / "cwd"
        work.mkdir()
        (work / "file with spaces.txt").write_text("text\n")
        (work / "quote's.txt").write_text("text\n")
        (work / "Folder with spaces").mkdir()
        (script_dir / "history.txt").write_text("old query\n")
        home = case / "home"
        home.mkdir()
        (home / "fixture.txt").write_text("home fixture")
        # Select the native find branch deterministically without depending on installed fd.
        bin_dir = case / "bin"
        bin_dir.mkdir()
        for command in [
            "bash",
            "realpath",
            "dirname",
            "mkdir",
            "cp",
            "touch",
            "sort",
            "readlink",
            "file",
            "tac",
            "find",
            "sed",
            "awk",
            "getconf",
            "xargs",
        ]:
            path = shutil.which(command)
            if path:
                (bin_dir / command).symlink_to(path)
        (bin_dir / "notify-send").write_text("#!/usr/bin/env bash\nexit 0\n")
        (bin_dir / "notify-send").chmod(0o755)
        env = os.environ | {
            "HOME": str(home),
            "XDG_STATE_HOME": str(case / "state"),
            "PATH": str(bin_dir),
            "TEST_RUNTIME": str(case / "runtime"),
        }

        def run(*arguments):
            result = subprocess.run(
                ["bash", str(script), *arguments],
                env=env,
                cwd=work,
                capture_output=True,
                timeout=10,
                check=False,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stderr, b"")
            return result.stdout

        listing = run()
        self.assertIn(b"file with spaces.txt\0icon\x1fapplication-text", listing)
        self.assertIn(b"quote's.txt\0icon\x1fapplication-text", listing)
        self.assertIn(b"Folder with spaces/\0icon\x1ffolder-blue", listing)
        history = case / "state/rofi/history.txt"
        self.assertEqual(history.read_text(), "old query\n")
        self.assertIn(
            b"old query\0icon\x1f" + str(script_dir / "icons/history.svg").encode(),
            run(":sh"),
        )
        run("?missing")
        self.assertEqual(history.read_text(), "old query\n?missing\n")
        self.assertEqual((script_dir / "history.txt").read_text(), "old query\n")
        run(":ch")
        self.assertEqual(history.read_text(), "")
        env["XDG_STATE_HOME"] = ""
        run(":sh")
        self.assertEqual(
            (home / ".local/state/rofi/history.txt").read_text(), "old query\n"
        )

    def test_skhd_rendered_commands(self):
        executable = scratch / "record-command"
        log = scratch / "skhd-argv.txt"
        executable.write_text(
            '#!/usr/bin/env bash\nprintf "%s\\n" "$@" >> "$TEST_ARGV_LOG"\n'
        )
        executable.chmod(0o755)
        quoted = str(executable)
        osd_pkg = scratch / "sketchyhelper"
        (osd_pkg / "bin").mkdir(parents=True, exist_ok=True)
        osd_bin = osd_pkg / "bin/sketchy_osd"
        if not osd_bin.exists():
            osd_bin.symlink_to(executable)
        module_path = root / "modules/home/services/skhd/default.nix"
        expression = f"""let
          module = import {module_path};
          lib = rec {{
            mkIf = condition: value: value;
            getExe = package: package;
            mkEnableOption = description: {{}};
            types.str = {{}};
            khanelinix.mkOpt = type: default: description: {{}};
            attrByPath = path: default: value: default;
            optionalString = condition: value: if condition then value else "";
            mkForce = value: value;
            hm.dag.entryAfter = dependencies: value: value;
          }};
          config = {{
            khanelinix.services.skhd.enable = true;
            khanelinix.suites.business.enable = false;
            home.homeDirectory = "/fixture";
          }};
          pkgs = {{ sketchybar = "{quoted}"; yabai = "{quoted}";
            kitty = "{quoted}"; khanelinix.sketchyhelper = "{osd_pkg}";
            stdenv.hostPlatform.isDarwin = false; }};
        in (module {{ inherit lib config pkgs; }}).config.services.skhd.config"""
        rendered = subprocess.check_output(
            ["nix", "eval", "--impure", "--raw", "--expr", expression], text=True
        )
        bindings = {}
        for modes, chord, action in re.findall(
            r"^([a-z, ]+) < (.+?) [;:] (.+)$", rendered, re.MULTILINE
        ):
            for mode in modes.split(", "):
                self.assertNotIn((mode, chord), bindings)
                bindings[mode, chord] = action
        self.assertEqual(bindings["default", "ctrl - escape"], "window")
        self.assertEqual(bindings["window", "ctrl - escape"], "scripts")
        self.assertEqual(bindings["scripts", "ctrl - escape"], "window")
        for mode in ("window", "scripts"):
            self.assertEqual(bindings[mode, "escape"], "default")
            self.assertIn(f":: {mode} : ", rendered)
        for index in range(1, 5):
            self.assertIn(
                "query --displays --display",
                bindings["default", f"shift + lalt - {index}"],
            )

        env = os.environ | {"TEST_ARGV_LOG": str(log)}
        launch = scratch / "launchctl"
        launch.symlink_to(executable) if not launch.exists() else None
        env["PATH"] = str(scratch) + ":" + env["PATH"]
        uid = subprocess.check_output(["id", "-u"], text=True).strip()
        for key, expected in [
            (
                "ctrl + lalt + cmd - r",
                ["kickstart", "-k", f"gui/{uid}/org.nixos.yabai"],
            ),
            (
                "shift + lalt + cmd - r",
                ["kickstart", "-k", f"gui/{uid}/org.nix-community.home.skhd"],
            ),
            ("shift + lalt - x", ["-m", "space", "--mirror", "x-axis"]),
            ("shift + lalt - f", ["-m", "space", "--layout", "float"]),
            (
                "shift + lalt - p",
                [
                    "-m",
                    "window",
                    "--space",
                    "prev",
                    "-m",
                    "space",
                    "--focus",
                    "prev",
                    "--trigger",
                    "windows_on_spaces",
                ],
            ),
        ]:
            command = bindings["default", key]
            log.write_text("")
            subprocess.run(["bash", "-c", command], env=env, check=True)
            self.assertEqual(log.read_text().splitlines(), expected)

        for mode in ("default", "window", "scripts"):
            for key, expected in [
                ("sound_up", ["volume", "up"]),
                ("sound_down", ["volume", "down"]),
                ("mute", ["mute"]),
                ("brightness_up", ["brightness", "up"]),
                ("brightness_down", ["brightness", "down"]),
            ]:
                command = bindings[mode, key]
                log.write_text("")
                subprocess.run(["bash", "-c", command], env=env, check=True)
                self.assertEqual(log.read_text().splitlines(), expected)

    def test_cpu_callback(self):
        bin_dir = scratch / "cpu-bin"
        bin_dir.mkdir(exist_ok=True)
        ps = bin_dir / "ps"
        ps.write_text(
            "#!/usr/bin/env bash\nprintf '%s\\n' '1 100 Sun Oct 11 09:00:00 2026 /bin/SketchyBar' '42 99.5 Sun Oct 11 09:00:00 2026 /Applications/Busy App' '43 10 Sun Oct 11 09:00:00 2026 /bin/idle'\n"
        )
        ps.chmod(0o755)
        subprocess.run(
            [args.lua, str(root / "tests/graphical-workflows-cpu.lua"), str(root)],
            env=os.environ | {"PATH": str(bin_dir) + ":" + os.environ["PATH"]},
            check=True,
        )

    def test_waybar_tailscale_helper(self):
        spec = importlib.util.spec_from_file_location(
            "waybar_tailscale_helper",
            root
            / "modules/home/programs/graphical/bars/waybar/modules/tailscale-helper.py",
        )
        helper = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(helper)

        running_payload = {
            "BackendState": "Running",
            "CurrentTailnet": {"Name": "khaneliman & <tailnet>"},
            "Self": {
                "DNSName": "khanelinix.taild8431e.ts.net.",
                "TailscaleIPs": ["fd7a:115c::1", "100.91.175.48"],
                "Online": True,
            },
            "ExitNodeStatus": {"ID": "exit1", "Online": True},
            "Peer": {
                "k1": {
                    "ID": "exit1",
                    "HostName": "exit-box",
                    "DNSName": "exit-box.taild8431e.ts.net.",
                    "TailscaleIPs": ["100.91.1.2"],
                    "Online": True,
                },
                "k2": {
                    "ID": "p2",
                    "HostName": "offline-box",
                    "DNSName": "offline-box.taild8431e.ts.net.",
                    "TailscaleIPs": ["100.91.1.3"],
                    "Online": False,
                },
            },
            "Health": [],
        }
        connected = helper.build_payload(running_payload, None)
        self.assertEqual(connected["text"], helper.ICON_CONNECTED)
        self.assertEqual(connected["class"], "connected")
        self.assertIn("Connected", connected["tooltip"])
        self.assertIn("100.91.175.48", connected["tooltip"])
        self.assertIn("khanelinix.taild8431e.ts.net", connected["tooltip"])
        self.assertNotIn("khanelinix.taild8431e.ts.net.", connected["tooltip"])
        self.assertIn("khaneliman &amp; &lt;tailnet&gt;", connected["tooltip"])
        self.assertIn("Exit Node:", connected["tooltip"])
        self.assertIn("exit-box", connected["tooltip"])
        self.assertIn("1/2 online", connected["tooltip"])

        offline_payload = {
            "BackendState": "Running",
            "Self": {"Online": False},
            "Health": ["relay <ord> unreachable"],
        }
        offline = helper.build_payload(offline_payload, None)
        self.assertEqual(helper.ICON_WARNING, "\U000f0ecc")
        self.assertEqual(offline["text"], helper.ICON_WARNING)
        self.assertEqual(offline["class"], "warning")
        self.assertIn("Offline", offline["tooltip"])
        self.assertIn("relay &lt;ord&gt; unreachable", offline["tooltip"])

        stopped_payload = {
            "BackendState": "Stopped",
            "Self": {"Online": False},
            "Health": ["Tailscale is stopped."],
        }
        stopped = helper.build_payload(stopped_payload, None)
        self.assertEqual(stopped["text"], helper.ICON_DISCONNECTED)
        self.assertEqual(stopped["class"], "disconnected")
        self.assertIn("Stopped", stopped["tooltip"])
        self.assertNotIn("Tailscale is stopped.", stopped["tooltip"])

        needs_login = helper.build_payload(
            {"BackendState": "NeedsLogin", "Self": {"Online": False}}, None
        )
        self.assertEqual(needs_login["text"], helper.ICON_WARNING)
        self.assertEqual(needs_login["class"], "warning")
        self.assertIn("Needs Login", needs_login["tooltip"])

        unavailable = helper.build_payload(None, "tailscale CLI not found")
        self.assertEqual(unavailable["text"], helper.ICON_DISCONNECTED)
        self.assertEqual(unavailable["class"], "disconnected")
        self.assertIn("Unavailable", unavailable["tooltip"])
        self.assertIn("tailscale CLI not found", unavailable["tooltip"])

        # Toggle down when running and fall back from .waybar-wrapped to waybar.
        calls = []

        def fake_run(argv, **kwargs):
            calls.append((argv, kwargs))
            if argv[:3] == ["tailscale", "status", "--json"]:
                return subprocess.CompletedProcess(
                    argv, 0, stdout=json.dumps(running_payload), stderr=""
                )
            if argv == ["pkill", "-RTMIN+9", "-x", ".waybar-wrapped"]:
                return subprocess.CompletedProcess(argv, 1, stdout="", stderr="")
            return subprocess.CompletedProcess(argv, 0, stdout="", stderr="")

        with patch.dict(os.environ, {"WAYBAR_TAILSCALE_SIGNAL": "9"}):
            self.assertEqual(helper.toggle(run=fake_run), 0)
        self.assertEqual(
            [c[0] for c in calls],
            [
                ["tailscale", "status", "--json"],
                ["tailscale", "down"],
                ["pkill", "-RTMIN+9", "-x", ".waybar-wrapped"],
                ["pkill", "-RTMIN+9", "-x", "waybar"],
            ],
        )

        # Toggle up when stopped.
        calls.clear()

        def fake_run_stopped(argv, **kwargs):
            calls.append((argv, kwargs))
            if argv[:3] == ["tailscale", "status", "--json"]:
                return subprocess.CompletedProcess(
                    argv, 0, stdout=json.dumps(stopped_payload), stderr=""
                )
            return subprocess.CompletedProcess(argv, 0, stdout="", stderr="")

        self.assertEqual(helper.toggle(run=fake_run_stopped), 0)
        self.assertEqual(calls[1][0], ["tailscale", "up"])
        self.assertEqual(calls[2][0], ["pkill", "-RTMIN+9", "-x", ".waybar-wrapped"])

        # Copy IP pipes IPv4 to wl-copy and notifies; missing IP only notifies.
        calls.clear()
        self.assertEqual(helper.copy_ip(run=fake_run), 0)
        self.assertEqual(calls[1][0], ["wl-copy"])
        self.assertEqual(calls[1][1]["input"], "100.91.175.48")
        self.assertEqual(calls[2][0][:4], ["notify-send", "-a", "Tailscale", "-t"])
        self.assertIn("100.91.175.48", calls[2][0])

        calls.clear()
        self.assertEqual(helper.copy_ip(run=fake_run_stopped), 0)
        self.assertFalse(any(c[0] == ["wl-copy"] for c in calls))
        self.assertIn("Tailscale IP unavailable", calls[1][0])


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]])
