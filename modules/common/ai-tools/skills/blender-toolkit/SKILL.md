---
name: blender-toolkit
description: Model, inspect, rig, render, or review Blender game assets. Use for .blend edits, live Blender MCP sessions, parallel modeling, reference matching, topology or normals repair, and glTF or FBX export checks.
---

# Blender Toolkit

## Match the evidence to the request

- **Review supplied images only:** Compare what is visible, point to the
  mismatch, and suggest the next correction. A gap in a render does not prove
  missing faces. State what the images cannot establish and stop without running
  Blender. During an authorized edit, use the review to guide the next change
  instead.
- **Inspect a file or render a preview:** Check the requested scene, frame, and
  view without resaving the source. Return findings or the inspected images. For
  blank or misleading renders, check the
  [inspection setup](references/visual-iteration.md#choose-a-view-that-can-settle-the-question).
- **Create or edit:** Preserve an editable `.blend` and the last accepted state.
  For a local correction, work on that state, not an older generator output.
  Reopen the saved result and check both the change and the regions that should
  have stayed fixed.
- **Export or integrate:** Follow [export acceptance](references/export.md).
  Keep trial exports outside watched asset directories until ready for a runtime
  test. Do not replace the production asset with a rejected draft. Distinguish a
  clean re-import from a check in the target runtime.

## Choose the working state

Identify the source, reference, intended viewing distance, and target format or
importer where relevant. Use project units, axes, origins, and budgets. Mark
inferred dimensions or camera choices as estimates and keep them editable.

- Before scripting, read [automation](references/automation.md) for evaluated
  geometry, background jobs, and checkpoint copies. A saved revision may differ
  from the open scene.
- When asked to use Blender MCP, verify the assigned
  [live connection](references/live-sessions.md), file, and viewport before
  editing. Report a failed connection rather than silently switching to a
  background job.
- For independent assets or replaceable parts, follow
  [parallel modeling](references/parallel-modeling.md). Run independent workers
  concurrently when authorized and available. Keep coupled edits and final
  assembly with one writer.

## Choose the edit

Start with the silhouette and fit at the intended scale. Use sculpting to
explore volume, direct topology where edge flow or precise seams matter, and
modifiers for adjustable repetition or bevels. Preserve vertex correspondence
where weights, shape keys, or fitted parts depend on it. For a hinged prop, test
the pivot and swing clearance on a simple blockout before adding seams or
surface wear.

- **Match artwork or correct a visible defect:** Set up a
  [visual comparison](references/visual-iteration.md) before the first edit.
  Check which objects contribute to the feature, including curves, instances,
  and separate layers such as lashes or fur.
- **Build or reshape anatomy, hair, or junctions:** Use
  [character construction](references/character-construction.md) to choose a
  base, move coupled features, and protect seams.
- **Repair normals, join surfaces, or solve vertex positions:** Use
  [mesh surgery](references/mesh-surgery.md) before booleans, remeshing,
  subdivision, cuts, or custom solvers.
- **Pose, skin, or retarget:** Use [rigging](references/rigging.md) to
  distinguish playback errors from deformation problems before editing weights.

Report the artifact paths, what you inspected, and any remaining mismatch. Keep
appearance, geometry, and runtime findings separate: a convincing render cannot
establish clean topology, and a valid mesh cannot establish likeness.
