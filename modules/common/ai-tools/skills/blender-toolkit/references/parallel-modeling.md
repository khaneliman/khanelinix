# Parallel modeling

## Agree on the fit before splitting

The coordinator owns the assembly, shared libraries and final export. Split by
independent asset or replaceable collection, not by edits to the same mesh, rig
or material. Keep continuous topology and deformation across a seam with one
owner. Build shared dependencies first and freeze a saved baseline; never treat
a file on disk as a snapshot of unsaved edits.

Give each worker a self-contained assignment:

- Read-only baseline revision and references, Blender version, style, units,
  axes, origin, attachment coordinates, tolerances and runtime constraints.
- One named collection, a unique prefix for new data blocks, and a fresh
  absolute output directory for scripts, blend files, textures, caches, logs and
  previews. Redirect inherited bake and render paths before writing.
- Acceptance checks, compute budget, dependencies and handoff location. For
  example, a tabletop and legs can share a world-space contact plane without
  either worker needing the other's file.

## Run without sharing state

Use [headless jobs](automation.md) in separate processes. Workers can read the
same immutable inputs; save only to private paths. No MCP port is needed. If
live control is required, follow [live sessions](live-sessions.md) for each
writer. With one verified connection, serialize live edits and parallelize
independent preparation or review, not tool calls into the same session.

Dispatch ready parts together. Bound concurrent jobs by available memory and
CPU; divide render threads with `--threads` and queue heavy GPU work when memory
is tight. Use cheap previews for iteration. Start the next ready part as
capacity frees up rather than waiting for the slowest sibling.

Each worker builds, reopens, inspects and corrects its own part without waiting
for routine approval. Return the baseline revision, exact blend path and
collection, external dependencies, check results, preview evidence and remaining
issues. Stop on a conflicting interface rather than changing it unilaterally.
Retry only affected parts in fresh directories; never consume partial output or
infer success from a file left by an earlier attempt.

## Assemble once per revision

1. Check handoffs against the agreed baseline and interfaces. Reject missing,
   stale or colliding parts before assembly. Inspect dependencies too: a
   modifier or parent can pull in a worker's reference geometry.
2. Open a fresh copy of the baseline. Append only each approved collection with
   `bpy.data.libraries.load(path, link=False)` and attach the returned
   collection to its intended parent. Replace any designated placeholders only
   in the candidate. Rebuild from the baseline on retry, not on top of the last
   import. For independent deliverables, validate each separately.
3. Save to a new checkpoint and reopen. Verify expected objects appear once,
   shared materials and rigs resolve, and evaluated transforms, contacts,
   clearances and silhouettes agree in context. Inspect the combined render and
   run the requested [export checks](export.md) on the assembly.
4. Retain editable sources and required dependencies. Before removing worker
   scratch, verify the deliverable resolves without it; move or pack required
   resources and recheck. Release only task-owned processes and scratch.
