#!/usr/bin/env python3
"""Tests for sync-cua-node-paths.py."""

from __future__ import annotations

import importlib.util
import json
import os
import stat
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

MODULE_PATH = Path(__file__).with_name("sync-cua-node-paths.py")
SPEC = importlib.util.spec_from_file_location("sync_cua_node_paths", MODULE_PATH)
assert SPEC is not None and SPEC.loader is not None
sync = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(sync)

OLD_CUA = (
    "/nix/store/vb6rhxsrjb5n3j88mww0b70k69mk4f7m-"
    "codex-desktop-appshots-26.1103.60933/opt/codex-desktop/resources/cua_node"
)
NEW_CUA = (
    "/nix/store/jgw570w5ba9bbx2s52fgdhia36gn80zj-"
    "codex-desktop-appshots-26.1212.41730/opt/codex-desktop/resources/cua_node"
)
OLD_CLI = "/nix/store/wp968d3vbi764cpjksri3m35i8p4w29h-codex-0.167.0-direct/bin/codex"
NEW_CLI = "/nix/store/7pizf0q8n9d7ibg1pz28nb39852xq4l5-codex-0.177.3-direct/bin/codex"


class SyncCuaNodePathsTest(unittest.TestCase):
    def test_resolve_cua_node_dir_dereferences_symlink_join_wrapper(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_cua = (
                root / "base-pkg" / "opt" / "codex-desktop" / "resources" / "cua_node"
            )
            (base_cua / "bin").mkdir(parents=True)
            base_node_repl = base_cua / "bin" / "node_repl"
            base_node_repl.write_text("#!/bin/sh\n", encoding="utf-8")

            wrapper = root / "wrapper-pkg"
            (wrapper / "bin").mkdir(parents=True)
            wrapper_bin = wrapper / "bin" / "codex-desktop"
            wrapper_bin.write_text("#!/bin/sh\n", encoding="utf-8")
            wrapper_cua_bin = (
                wrapper / "opt" / "codex-desktop" / "resources" / "cua_node" / "bin"
            )
            wrapper_cua_bin.mkdir(parents=True)
            (wrapper_cua_bin / "node_repl").symlink_to(base_node_repl)

            profile_bin = root / "profile" / "bin" / "codex-desktop"
            profile_bin.parent.mkdir(parents=True)
            profile_bin.symlink_to(wrapper_bin)

            self.assertEqual(
                sync.resolve_cua_node_dir(profile_bin),
                str(base_cua.resolve()),
            )
            with patch.dict(os.environ, PATH=str(root / "missing")):
                self.assertIsNone(
                    sync.resolve_cua_node_dir(root / "missing" / "codex-desktop")
                )

    def test_sync_plugin_manifest_rewrites_args_command_env_and_is_idempotent(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            codex_home = Path(tmp)
            manifest = (
                codex_home
                / "plugins"
                / "cache"
                / "openai-bundled"
                / "unified-computer-use"
                / "26.1103.60933"
                / ".mcp.json"
            )
            manifest.parent.mkdir(parents=True)
            manifest.write_text(
                json.dumps(
                    {
                        "mcpServers": {
                            "cua_repl": {
                                "command": "/bin/sh",
                                "args": [
                                    "-c",
                                    'exec "$@"',
                                    "cua-repl",
                                    f"{OLD_CUA}/bin/node_repl",
                                ],
                                "env": {
                                    "NODE_REPL_NODE_MODULE_DIRS": f"{OLD_CUA}/lib/node_modules",
                                    "NODE_REPL_NODE_PATH": f"{OLD_CUA}/bin/node",
                                    "NODE_REPL_TRUSTED_CODE_PATHS": f"/home/u/.config/codex:{OLD_CUA}/lib/node_modules",
                                    "CODEX_CLI_PATH": OLD_CLI,
                                    "UNRELATED": "keep-me’s",
                                },
                            },
                            "direct_variant": {
                                "command": f"{OLD_CUA}/bin/node_repl",
                                "env": {
                                    "CODEX_CLI_PATH": "/usr/local/bin/custom-codex"
                                },
                            },
                        }
                    },
                    indent=2,
                    ensure_ascii=False,
                )
                + "\n",
                encoding="utf-8",
            )

            changed = sync.sync_codex_home(codex_home, NEW_CUA, NEW_CLI)
            self.assertEqual(changed, [manifest])

            raw_updated = manifest.read_text(encoding="utf-8")
            self.assertIn("keep-me’s", raw_updated)
            updated = json.loads(raw_updated)
            cua = updated["mcpServers"]["cua_repl"]
            self.assertEqual(cua["args"][3], f"{NEW_CUA}/bin/node_repl")
            self.assertEqual(
                cua["env"]["NODE_REPL_NODE_MODULE_DIRS"], f"{NEW_CUA}/lib/node_modules"
            )
            self.assertEqual(cua["env"]["NODE_REPL_NODE_PATH"], f"{NEW_CUA}/bin/node")
            self.assertEqual(
                cua["env"]["NODE_REPL_TRUSTED_CODE_PATHS"],
                f"/home/u/.config/codex:{NEW_CUA}/lib/node_modules",
            )
            self.assertEqual(cua["env"]["CODEX_CLI_PATH"], NEW_CLI)
            self.assertEqual(cua["env"]["UNRELATED"], "keep-me’s")

            direct = updated["mcpServers"]["direct_variant"]
            self.assertEqual(direct["command"], f"{NEW_CUA}/bin/node_repl")
            self.assertEqual(
                direct["env"]["CODEX_CLI_PATH"], "/usr/local/bin/custom-codex"
            )

            mtime_before = manifest.stat().st_mtime_ns
            self.assertEqual(sync.sync_codex_home(codex_home, NEW_CUA, NEW_CLI), [])
            self.assertEqual(manifest.stat().st_mtime_ns, mtime_before)

    def test_sync_codex_config_scopes_to_node_repl_and_preserves_mode(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            codex_home = Path(tmp)
            config_path = codex_home / "config.toml"
            config_path.write_text(
                f"""# Top comment
notify = ["/nix/store/00000000000000000000000000000000-codex-notify/bin/codex-notify"]

[mcp_servers.node_repl]
command = "/nix/store/11111111111111111111111111111111-codex-browser-use/bin/codex-node-repl-mcp"

[mcp_servers.node_repl.env]
NODE_REPL_NODE_MODULE_DIRS = "{OLD_CUA}/lib/node_modules"
NODE_REPL_NODE_PATH = "{OLD_CUA}/bin/node"
NODE_REPL_TRUSTED_CODE_PATHS = "/home/u/.config/codex:{OLD_CUA}/lib/node_modules"
CODEX_CLI_PATH = "{OLD_CLI}"

[[skills.config]]
CODEX_CLI_PATH = "{OLD_CLI}"

[mcp_servers.other.env]
NODE_REPL_NODE_PATH = "{OLD_CUA}/bin/node"
CODEX_CLI_PATH = "{OLD_CLI}"
""",
                encoding="utf-8",
            )
            os.chmod(config_path, 0o600)

            changed = sync.sync_codex_home(codex_home, NEW_CUA, NEW_CLI)
            self.assertEqual(changed, [config_path])
            self.assertEqual(stat.S_IMODE(config_path.stat().st_mode), 0o600)

            text = config_path.read_text(encoding="utf-8")
            self.assertIn(
                f'NODE_REPL_NODE_MODULE_DIRS = "{NEW_CUA}/lib/node_modules"', text
            )
            self.assertIn(f'NODE_REPL_NODE_PATH = "{NEW_CUA}/bin/node"', text)
            self.assertIn(
                f'NODE_REPL_TRUSTED_CODE_PATHS = "/home/u/.config/codex:{NEW_CUA}/lib/node_modules"',
                text,
            )
            self.assertIn(f'CODEX_CLI_PATH = "{NEW_CLI}"', text)
            # Sections outside [mcp_servers.node_repl(.env)] remain untouched.
            self.assertIn(f'[[skills.config]]\nCODEX_CLI_PATH = "{OLD_CLI}"', text)
            self.assertIn(
                f'[mcp_servers.other.env]\nNODE_REPL_NODE_PATH = "{OLD_CUA}/bin/node"\nCODEX_CLI_PATH = "{OLD_CLI}"',
                text,
            )
            self.assertEqual(sync.sync_codex_home(codex_home, NEW_CUA, NEW_CLI), [])

    def test_fresh_codex_home_is_clean_noop(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(
                sync.main(["--codex-home", tmp, "--cua-node-dir", NEW_CUA]), 0
            )


if __name__ == "__main__":
    unittest.main()
