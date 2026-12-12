# Live MCP sessions

The Blender Lab server exposes Model Context Protocol (MCP) tools to the client.
The add-on listens inside Blender and executes Python. A server entry or
listening socket alone proves neither connectivity nor scene identity. Check the
actual bridge and tool schemas; other implementations need their own startup
procedure.

## Reuse, start, or stop

1. Identify the named client, its configured host and port, and the intended
   file or new scene. A shell export does not change an already configured
   client's `BLENDER_MCP_HOST` or `BLENDER_MCP_PORT`.
2. Check who owns the loopback endpoint. For a known Blender session, verify it
   below before reuse. For a different or unidentified owner, leave it alone.
   Use a separate authorized connection or report the conflict. Never kill
   another process or load a different file over unsaved work.
3. If the endpoint is free and a new window is authorized, use the configured
   add-on or the session-only bootstrap below. Keep the listener on loopback and
   restrict access to trusted clients. Do not change preferences, install a
   different bridge, or enable autostart to make a task work.

## Verify before editing

Use the assigned live tools, not their `*_for_cli` counterparts:

- Check `get_blendfile_summary_path_info` for the path and save state. Confirm
  the active scene, view layer, frame, mode, selection, and expected objects
  with `get_objects_summary` and targeted queries. An empty path alone cannot
  identify a new scene.
- Inspect `get_screenshot_of_area_as_image(area_ui_type="VIEW_3D")` or the
  equivalent window capture. Confirm it shows the intended scene, not a splash
  screen or another file.
- If the path or contents disagree, stop before writing. Recheck after a file
  open or reconnect: the timer can outlive the file. Preserve unsaved work with
  a [checkpoint copy](automation.md#save-and-verify-checkpoints) before
  destructive changes.

For parallel live edits assign one writer per Blender process, port, named
client connection, and file. Different collections or ports alone do not isolate
tool calls. With one connection, serialize edits and split independent
[preparation or review](parallel-modeling.md).

## Session-only bootstrap for Blender Lab

Resolve `blender-mcp` from the configured server command, `PATH`, or an explicit
`BLENDER_MCP_EXECUTABLE`. For the Nix package, resolve symlinks and look under
`<package>/share/blender-mcp/addon`; elsewhere locate the equivalent parent of
`blender_mcp_addon`. Check `blender_manifest.toml` against the installed Blender
version and record both versions. Verify the modules below exist in this release
before using this example. Test the client through its packaged command:
importing `blmcp` in a shell Python can miss wrapped dependencies.

Export that parent as `BLENDER_MCP_ADDON_PATH` and set `BLENDER_MCP_PORT` to the
port of the assigned loopback client. Save this as a task-owned script. It
starts only the listener and its polling timer, without registering preference
panels or relying on an installed extension entry.

```python
import os
import sys
from pathlib import Path

import bpy

addon = Path(os.environ["BLENDER_MCP_ADDON_PATH"]).resolve()
if not (addon / "blender_mcp_addon" / "__init__.py").is_file():
    raise RuntimeError(f"MCP add-on not found at {addon}")
sys.path.insert(0, str(addon))
from blender_mcp_addon import execute_interactive, mcp_to_blender_server

mcp_to_blender_server.start("127.0.0.1", int(os.environ["BLENDER_MCP_PORT"]))
bpy.app.timers.register(
    execute_interactive.run,
    first_interval=mcp_to_blender_server.TIMER_INTERVAL_ACTIVE,
    persistent=True,
)
```

Launch with
`blender --factory-startup --disable-autoexec /absolute/source.blend --python /absolute/bootstrap.py`.
Omit the file for a new scene. [Verify the live route](#verify-before-editing)
before modeling. Close only disposable sessions you started, not a session the
user expects to keep editing.
