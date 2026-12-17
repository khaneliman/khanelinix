import contextlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import update_screenshots as us


class ScreenshotHelpersTest(unittest.TestCase):
    def test_parse_mode_accepts_optional_refresh(self):
        self.assertEqual(us.parse_mode("2560x1440@60"), (2560, 1440, 60))
        self.assertEqual(us.parse_mode("3440x1440"), (3440, 1440, 60))
        with self.assertRaises(ValueError):
            us.parse_mode("wide")

    def test_compute_headless_position_clears_all_monitors(self):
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

    def test_build_headless_waybar_config_selects_full_bar_and_sanitizes(self):
        raw = [
            {
                "output": "DP-3",
                "modules-right": ["group/control-center"],
            },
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
        result = us.build_headless_waybar_config(
            raw,
            output_name="HEADLESS-1",
            workspace_id="11",
            sanitize=True,
            demo_dbus_address="unix:path=/tmp/demo-bus",
        )
        self.assertEqual(len(result), 1)
        bar = result[0]
        self.assertEqual(bar["output"], "HEADLESS-1")
        self.assertFalse(bar["hyprland/workspaces"]["all-outputs"])
        self.assertEqual(bar["hyprland/workspaces"]["format-icons"]["11"], "󰎤")
        self.assertEqual(
            bar["hyprland/workspaces"]["window-rewrite"][
                "class<khanelinix-showcase-nvim>"
            ],
            "",
        )
        self.assertEqual(
            bar["hyprland/workspaces"]["window-rewrite-group-threshold"], 4
        )
        self.assertIn("42%", bar["custom/codexbar"]["exec"])
        self.assertIn('"3"', bar["custom/github"]["exec"])
        self.assertIn('{"text":"","tooltip":""}', bar["custom/privacy"]["exec"])
        self.assertNotIn("restart-interval", bar["custom/privacy"])
        self.assertIn(
            "DBUS_SESSION_BUS_ADDRESS='unix:path=/tmp/demo-bus' swaync-client -swb",
            bar["custom/notification"]["exec"],
        )

    def test_build_headless_waybar_config_live_bar_preserves_execs(self):
        raw = [
            {
                "output": "DP-1",
                "modules-right": ["group/stats", "group/control-center"],
                "custom/codexbar": {"exec": "real-codexbar"},
                "custom/privacy": {"exec": "real-priv", "restart-interval": 5},
            }
        ]
        bar = us.build_headless_waybar_config(
            raw,
            output_name="HEADLESS-2",
            workspace_id="12",
            sanitize=False,
            demo_dbus_address=None,
        )[0]
        self.assertEqual(bar["custom/codexbar"]["exec"], "real-codexbar")
        self.assertEqual(bar["custom/privacy"]["exec"], "real-priv")
        self.assertEqual(bar["custom/privacy"]["restart-interval"], 5)

    def test_terminal_argv_formats_kitty_and_ghostty(self):
        cwd = Path("/repo")
        self.assertEqual(
            us.terminal_argv(
                "kitty",
                window_class="demo",
                title="nvim",
                cwd=cwd,
                command=["nvim", "-n", "flake.nix"],
            ),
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
        self.assertEqual(
            us.terminal_argv(
                "ghostty",
                window_class="demo",
                title="yazi",
                cwd=cwd,
                command=["yazi", "/repo"],
                macos=True,
            ),
            [
                "ghostty",
                "--title=yazi",
                "--working-directory=/repo",
                "-e",
                "yazi",
                "/repo",
            ],
        )

    def test_update_readme_section_inserts_and_preserves_other_platform(self):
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
        after_linux = us.update_readme_section(original, "nixos", linux_entries)
        self.assertIn("https://example.com/mac.png", after_linux)
        self.assertNotIn("old-nixos.png", after_linux)
        self.assertIn("<!-- screenshots:nixos:start -->", after_linux)
        self.assertIn("assets/screenshots/nixos-desktop.webp", after_linux)
        self.assertEqual(after_linux.count("<tr>"), 1)
        self.assertEqual(after_linux.count("<td "), 2)
        self.assertIn("## Resources\n\n- Link", after_linux)

        # Updating again replaces the marker block idempotently.
        updated_again = us.update_readme_section(
            after_linux, "nixos", linux_entries[:1]
        )
        self.assertEqual(updated_again.count("<!-- screenshots:nixos:start -->"), 1)
        self.assertNotIn("<table>", updated_again)
        self.assertIn("https://example.com/mac.png", updated_again)

        # Updating macOS preserves NixOS.
        mac_entries = [
            (us.MACOS_SHOTS["desktop"], "assets/screenshots/macos-desktop.webp"),
            (us.MACOS_SHOTS["bar"], "assets/screenshots/macos-bar.webp"),
        ]
        after_mac = us.update_readme_section(after_linux, "macos", mac_entries)
        self.assertIn("assets/screenshots/nixos-desktop.webp", after_mac)
        self.assertIn("assets/screenshots/macos-desktop.webp", after_mac)
        self.assertIn("assets/screenshots/macos-bar.webp", after_mac)
        self.assertNotIn("example.com/mac.png", after_mac)

    def test_cli_list_and_dry_run(self):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(us.main(["--list"]), 0)
        self.assertIn("control-center", out.getvalue())
        self.assertIn("macos", out.getvalue().lower())

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "flake.nix").write_text("{}\n", encoding="utf-8")
            (root / "README.md").write_text(
                "## Screenshots\n### NixOS\n", encoding="utf-8"
            )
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
            text = out.getvalue()
            self.assertIn("2560x1440@60", text)
            self.assertIn("assets/screenshots/nixos-desktop.webp", text)
            self.assertIn("assets/screenshots/nixos-control-center.webp", text)

    def test_select_shots_rejects_unknown(self):
        with self.assertRaises(ValueError):
            us.select_shots("linux", "desktop,bogus")
        with patch.object(us.platform, "system", return_value="Darwin"):
            self.assertEqual(us.detect_platform(), "macos")


if __name__ == "__main__":
    unittest.main()
