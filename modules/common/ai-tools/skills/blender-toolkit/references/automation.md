# Scripted and interactive execution

## Choose which state to inspect

Check the installed Blender version and tool signatures. Decide whether the
input is the open scene or a specific file on disk.

- **Live edit:** Follow [live sessions](live-sessions.md) to verify the named
  connection, file, and viewport. Prefer a dedicated tool, then a short `bpy`
  edit scoped to the requested region. Blender Lab's `execute_blender_code`
  returns data through a JSON-compatible `result` dict. After a timeout, query
  the affected data before replaying a change.
- **Saved revision:** Run Blender directly in the background on the exact
  checkpoint. Blender Lab's `*_for_cli` tools run another process, but can
  consult the live session and save a temporary copy of unsaved work for the
  same path. They prove neither live control nor what is on disk.

## Edit the owner, inspect the result

Check whether other objects share the mesh, material, or action. If only one
should change, isolate that data first. For repeatable jobs, mark owned data or
use a dedicated collection so reruns update it without duplicating objects,
materials, or actions. Never clear a user's scene to initialize a script.

Use the data API for context-independent edits. For an operator, inspect its
installed properties, set the view layer, selection, active object, and mode,
then check `poll()` and the return status. A context override cannot supply a
missing editor in background mode. In Edit Mode use `bmesh.from_edit_mesh` and
flush changes with `bmesh.update_edit_mesh`.

Compare at the same frame, subframe, and visibility. A viewport-disabled object
can report an identity world matrix after reload. Reveal it in the inspection
copy and update the view layer. For example, to measure one mesh object `obj` in
world space after modifiers:

```python
graph = bpy.context.evaluated_depsgraph_get()
evaluated = obj.evaluated_get(graph)
mesh = evaluated.to_mesh()
try:
    points = [evaluated.matrix_world @ v.co for v in mesh.vertices]
finally:
    evaluated.to_mesh_clear()
```

Edit the original data, not this temporary mesh. Check render-only differences
such as subdivision levels and modifier visibility in the render itself.

Keep reusable code on disk. File reloads discard session state such as
`bpy.app.driver_namespace`; changed helper modules already imported need
`importlib.reload` or a fresh process. Blender 5 actions use
`action.layers[].strips[].channelbags[].fcurves`, not `Action.fcurves`. Filter
by the [intended action slot](rigging.md).

## Run headless jobs

Use absolute paths and a fresh output location. Blender processes arguments in
order; load the source and set Python failure handling before the script:

```sh
blender --background --disable-autoexec /absolute/source.blend \
  --python-exit-code 1 --python /absolute/job.py -- --output /absolute/candidate.blend
```

The script must parse arguments after `--` and write the output itself. For a
new scene replace the input path with `--factory-startup`; factory startup still
contains objects. For an empty inspection scene use
`bpy.ops.wm.read_factory_settings(use_empty=True)` in a disposable process. Do
not enable embedded scripts just to open a third-party asset.

Let exceptions fail the job, retain stderr, and check both exit status and fresh
outputs. Validate one asset before a batch. Record input, version, settings,
results, and individual failures outside the installed skill. Track task
processes by launch PID: Nix wrappers can change process names and a live bridge
can also have `--python` in its command line.

## Save and verify checkpoints

Use a fresh absolute `.blend` path for each step. For a snapshot that leaves the
current file active:

```python
status = bpy.ops.wm.save_as_mainfile(
    filepath=step_path, copy=True, relative_remap=True, compress=True
)
if "FINISHED" not in status:
    raise RuntimeError(f"Checkpoint failed: {status}")
```

Use `copy=False` to continue editing the new file. After a copy, a plain
`save_mainfile()` still targets the original. Remapping keeps relative links
pointing to the same resources; it does not copy them. Save modified images
separately or pack them in the delivery copy. For portable handoffs, include
external files, make paths relative there, and verify without worker scratch. Do
not delete existing backups.

Reopen the checkpoint in a separate process. Confirm objects, visibility, and
dependencies. Compare protected data before and after a local edit, such as
coordinates outside the mask, group weights, bone rest endpoints, or keyframes.
Hashes can show unchanged data, not how the result looks.

## External assets and previews

For imported assets, record the source URL, asset identity, license or
attribution, files, and texture dependencies. Verify scale, axes, origin,
materials, and contents after import. Use only available services and
credentials; library access is not implied.

For thumbnails, turntables, or sprite sheets, fix the camera, projection,
lighting, color management, resolution, transparency, and frame range. Inspect
the output at delivery size for silhouette, framing, alpha, and crop.

## Isolate preference probes

Create scratch directories before setting `BLENDER_USER_RESOURCES`,
`BLENDER_USER_CONFIG`, `BLENDER_USER_SCRIPTS`, and `BLENDER_USER_EXTENSIONS`.
Missing directories can fall back to real preferences; environment overrides
alone are not a safety boundary. Enforce filesystem isolation with a read-only
real filesystem and only scratch writable, for example through bubblewrap.
Verify the resolved `CONFIG` path before saving and hash real preferences before
and after the probe.

Enabling an extension can save preferences. Combining it with
`--factory-startup` can persist factory defaults over existing choices; omit
factory startup when testing preservation of preferences. If an accidental write
occurs, a running GUI may retain earlier preferences in memory. Do not restart
it or claim recovery without verification.

## Sources

- [Operator context](https://docs.blender.org/api/current/info_gotchas_operators.html)
- [Evaluated geometry](https://docs.blender.org/api/current/bpy.types.Depsgraph.html)
- [Save operators](https://docs.blender.org/api/current/bpy.ops.wm.html)
- [Command-line arguments](https://docs.blender.org/manual/en/latest/advanced/command_line/arguments.html)
