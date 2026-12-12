# Export acceptance

Export a separate candidate from the intended scene or collection. Set object
selection, visibility, modifiers, materials, skinning, and animation explicitly.
Keep the editable source intact.

- **Format round trip:** Import into an empty scene so the original cannot hide
  missing objects. Check external files from the delivery location.
- **Runtime delivery:** Load the exact candidate through the target importer.
  Verify the model, materials, and clips selected in gameplay. If the runtime is
  unavailable, report the clean import separately from the untested target.

## Find the first mismatch

Compare the same view, pose, and clip time in renders or runtime captures. Check
scale, transforms, hierarchy, winding, normals, UVs, materials, skeleton,
weights, animation, and dependencies as applicable.

- **Source vs. prepared copy:** If baking, applying modifiers, or trimming
  weights changed the result, inspect that step. A faithful re-import can
  reproduce a preparation mistake.
- **Export input vs. clean import:** Inspect the file and exporter warnings. A
  missing mesh node points to export scope; a node present in the file but
  absent in the scene points to import or visibility.
- **Clean import matches but runtime differs:** Check what the target importer
  actually reads, how it converts axes and units, and how it plays the clip.

## Scale, bounds, or vertex count changed

Check local and world transforms, parent inverses, origin, and negative or
non-uniform scale before applying transforms. Preserve a bound rig's rest
relationship. Verify axis conversion before adding a compensating rotation.

For glTF bounds, map the file's authored mesh nodes to imported objects; mesh
data names can differ. Blender can add a bone-display `Icosphere` in the hidden
`glTF_not_exported` collection. Scene membership and object hide flags alone can
include that helper. For vertex budgets, use runtime counts: UV seams and hard
normals can split exported vertices.

## Geometry or skin changed

Check the evaluated modifier order on a preparation copy. Shape keys and
skinning limit which modifiers the installed exporter can apply. If
`Mesh.validate()` returns true, it made repairs. Inspect diagnostics and weight
ranges around each suspect modifier, then revalidate the saved copy. Applying
Subdivision Surface can push weights just above 1.0; a later Solidify can
duplicate the overshoot.

For a glTF skin mismatch, check the installed exporter and runtime versions.
Compare the same bend before and after limiting influences on the copy:

- Blender 5.2 drops weights at or below 0.0001, keeps the strongest up to Bone
  Influences (default 4) unless Include All Bone Influences is enabled, and
  normalizes the result.
- Bevy 0.19 reads only `JOINTS_0` and `WEIGHTS_0`. Exporting extra sets cannot
  preserve those influences there.

Apply the cutoff and effective limit, then normalize before authoring corrective
shape keys. Compare the predicted deformation change with the imported result.
For defects already in the source, see [rigging](rigging.md).

## Materials changed or textures are missing

When rebuilding material slots, save polygon material indices before clearing
slots. Re-append materials in order, restore the indices, and verify equality.
Re-appending alone lost face assignments. Recheck coverage after topology edits.

Trace all inputs driving the active Material Output, not the first Principled
node. For glTF, bake unsupported procedural detail if the target needs it. Check
imported UVs, texture color space, normal-map convention, alpha mode, and
dependency paths. Keep FBX-specific settings confined to FBX exports.

## Animation acceptance

Map expected clips to armatures, shape keys, actions, slots, and NLA tracks.
Check the installed exporter's animation mode rather than assuming every action
exports or NLA is required. Record clip names, frame ranges, frame rate,
sampling, loop behavior, and root motion.

Check support for constraints, drivers, simulations, and animated shader graphs.
Bake evaluated motion into supported channels where needed; baking cannot add
channel support. Inspect imported root trajectory, joint extremes, foot
contacts, shape keys, and clip boundaries.

## Sources

Use documentation matching the discovered Blender/exporter and runtime versions.

- [Blender glTF manual](https://docs.blender.org/manual/en/latest/addons/import_export/scene_gltf2.html)
- [Apply transforms](https://docs.blender.org/manual/en/latest/scene_layout/object/editing/apply.html)
- [Modifier stack](https://docs.blender.org/manual/en/latest/modeling/modifiers/introduction.html)
- [Bevy assets](https://docs.rs/bevy/latest/bevy/asset/) when Bevy consumes the
  asset; align cold-start import checks with the consuming toolkit.
