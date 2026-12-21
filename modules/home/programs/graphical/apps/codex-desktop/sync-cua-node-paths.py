#!/usr/bin/env python3
"""Rewrite stale Nix store cua_node and CODEX_CLI_PATH paths in Codex state."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import stat
import sys
import tempfile
from pathlib import Path
from typing import Any

# Matches the Nix store prefix up through .../opt/codex-desktop/resources/cua_node
# so both direct paths and colon-delimited lists (such as NODE_REPL_TRUSTED_CODE_PATHS)
# update cleanly without spanning across adjacent entries.
CUA_NODE_RE = re.compile(
    r"/nix/store/[0-9a-z]{32}-codex-desktop[^\"':\s/\\]*/opt/codex-desktop/resources/cua_node(?=/|\"|'|:|$)"
)
CODEX_CLI_TOML_RE = re.compile(r'^(\s*CODEX_CLI_PATH\s*=\s*")(/nix/store/[^"]*)(".*)$')
TOML_SECTION_RE = re.compile(r"^\s*\[([^\[\]]+)\]\s*(?:#.*)?$")
TOML_ARRAY_TABLE_RE = re.compile(r"^\s*\[\[")


def resolve_cua_node_dir(codex_desktop_bin: Path | None) -> str | None:
    """Resolve the active base package's real cua_node store directory."""
    candidate = codex_desktop_bin
    if candidate is None or not candidate.exists():
        found = shutil.which("codex-desktop")
        if not found:
            return None
        candidate = Path(found)

    resolved_bin = candidate.resolve()
    node_repl = (
        resolved_bin.parent.parent
        / "opt"
        / "codex-desktop"
        / "resources"
        / "cua_node"
        / "bin"
        / "node_repl"
    )
    if not node_repl.exists():
        return None

    # Dereference symlinkJoin wrappers to the base derivation's real store path
    # so Node's process.execPath and NODE_REPL_TRUSTED_CODE_PATHS agree.
    return str(node_repl.resolve().parent.parent)


def atomic_write_text(path: Path, content: str) -> None:
    """Atomically replace path while preserving its file mode."""
    mode = stat.S_IMODE(path.stat().st_mode)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(content)
        os.chmod(tmp_path, mode)
        os.replace(tmp_path, path)
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise


def rewrite_cua_node(value: str, cua_node_dir: str) -> str:
    return CUA_NODE_RE.sub(lambda _: cua_node_dir, value)


def sync_plugin_manifest(
    manifest_path: Path, cua_node_dir: str, codex_cli: str | None
) -> bool:
    """Update stale Nix store paths in one unified-computer-use .mcp.json."""
    if manifest_path.is_symlink() or not manifest_path.is_file():
        return False

    try:
        raw = manifest_path.read_text(encoding="utf-8")
        data: Any = json.loads(raw)
    except (OSError, json.JSONDecodeError) as exc:
        print(f"warning: skipping unreadable {manifest_path}: {exc}", file=sys.stderr)
        return False

    if not isinstance(data, dict):
        return False
    servers = data.get("mcpServers")
    if not isinstance(servers, dict):
        return False

    changed = False
    for server in servers.values():
        if not isinstance(server, dict):
            continue

        command = server.get("command")
        if isinstance(command, str):
            updated = rewrite_cua_node(command, cua_node_dir)
            if updated != command:
                server["command"] = updated
                changed = True

        args = server.get("args")
        if isinstance(args, list):
            for idx, arg in enumerate(args):
                if isinstance(arg, str):
                    updated = rewrite_cua_node(arg, cua_node_dir)
                    if updated != arg:
                        args[idx] = updated
                        changed = True

        env = server.get("env")
        if isinstance(env, dict):
            for key, val in list(env.items()):
                if not isinstance(val, str):
                    continue
                if (
                    key == "CODEX_CLI_PATH"
                    and codex_cli
                    and val.startswith("/nix/store/")
                ):
                    updated = codex_cli
                else:
                    updated = rewrite_cua_node(val, cua_node_dir)
                if updated != val:
                    env[key] = updated
                    changed = True

    if not changed:
        return False

    atomic_write_text(
        manifest_path, json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    )
    return True


def sync_codex_config(
    config_path: Path, cua_node_dir: str, codex_cli: str | None
) -> bool:
    """Update stale Nix store paths in [mcp_servers.node_repl(.env)] of config.toml."""
    if config_path.is_symlink() or not config_path.is_file():
        return False

    try:
        raw = config_path.read_text(encoding="utf-8")
    except OSError as exc:
        print(f"warning: skipping unreadable {config_path}: {exc}", file=sys.stderr)
        return False

    section: str | None = None
    out_lines: list[str] = []
    changed = False

    for line in raw.splitlines(keepends=True):
        if TOML_ARRAY_TABLE_RE.match(line):
            section = None
            out_lines.append(line)
            continue

        header = TOML_SECTION_RE.match(line)
        if header:
            section = header.group(1).strip()
            out_lines.append(line)
            continue

        updated = line
        if section in ("mcp_servers.node_repl", "mcp_servers.node_repl.env"):
            updated = rewrite_cua_node(updated, cua_node_dir)
        if section == "mcp_servers.node_repl.env" and codex_cli:
            ending = (
                "\r\n"
                if updated.endswith("\r\n")
                else ("\n" if updated.endswith("\n") else "")
            )
            body = updated[: len(updated) - len(ending)] if ending else updated
            match = CODEX_CLI_TOML_RE.match(body)
            if match:
                updated = f"{match.group(1)}{codex_cli}{match.group(3)}{ending}"

        if updated != line:
            changed = True
        out_lines.append(updated)

    if not changed:
        return False

    atomic_write_text(config_path, "".join(out_lines))
    return True


def sync_codex_home(
    codex_home: Path, cua_node_dir: str, codex_cli: str | None
) -> list[Path]:
    """Rewrite all stale cua_node and CODEX_CLI_PATH entries under codex_home."""
    updated_paths: list[Path] = []
    plugin_root = (
        codex_home / "plugins" / "cache" / "openai-bundled" / "unified-computer-use"
    )
    if plugin_root.is_dir():
        for manifest in sorted(plugin_root.glob("*/.mcp.json")):
            if sync_plugin_manifest(manifest, cua_node_dir, codex_cli):
                updated_paths.append(manifest)

    config_path = codex_home / "config.toml"
    if sync_codex_config(config_path, cua_node_dir, codex_cli):
        updated_paths.append(config_path)

    return updated_paths


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--codex-home", required=True, type=Path)
    parser.add_argument("--codex-desktop-bin", type=Path)
    parser.add_argument("--cua-node-dir")
    parser.add_argument("--codex-cli")
    args = parser.parse_args(argv)

    cua_node_dir = args.cua_node_dir or resolve_cua_node_dir(args.codex_desktop_bin)
    if not cua_node_dir:
        return 0

    sync_codex_home(args.codex_home, cua_node_dir, args.codex_cli)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
