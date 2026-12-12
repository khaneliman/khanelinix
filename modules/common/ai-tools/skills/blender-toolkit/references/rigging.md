# Rigging and deformation

Check the loaded source at the failing frame. If the fault appears only after
export preparation or import, start with [export acceptance](export.md).

## The pose is wrong or changes on render

Compare evaluated bone heads and tails with the intended pose before editing
weights. If the bones miss their targets, check the armature, action and slot
assignment, constraints, and Nonlinear Animation (NLA) strips at that frame.

To test one action alone, use a study copy, select its intended slot on the
armature, and temporarily mute competing NLA tracks. If the pose now matches,
check strip timing, blending, and influence in the original playback setup.
Judge the final pose with the intended tracks and action assignments restored.

A direct pose-bone edit can match an IK target until rendering re-evaluates the
action. Key the study pose into a separate action copy, re-evaluate the frame,
then reopen the saved study and check it again.

## The bones move correctly but the mesh distorts

- **Body stretches.** Render the bare body at the same pose and camera. Compare
  suspect edges with rest lengths. One body edge stretched to 31.5 times its
  rest length during a reach; no garment edit could fix it. Check the Armature
  modifier's target, vertex groups, and envelope settings. Inspect which bones
  own the affected vertices and how their weights normalize. Automatic weights
  and nearest-bone or chain-distance estimates can all pick the wrong bone.
- **Garment follows the wrong limb.** Restrict weight donors by panel (torso,
  each sleeve), mixing across panels only at shared seams. A hand near a hem
  donated arm weights by proximity, pulling the torso into flaps during a crawl.
- **Surfaces intersect.** Check triangle intersections at rest and through the
  transition, not just standing clearance or distances between vertices. An
  exact rig transfer can preserve a defect already present at rest.

## Retargeting

Compare rest poses, bone axes, hierarchy, scale, and root or hip ownership. Show
the proposed mapping and unmapped or ambiguous bones. Resolve consequential
ambiguity from the rigs or ask; matching names alone cannot settle it. For
short, disconnected display bones, trace limb segments between successive joint
heads rather than using display tails. Preserve display lengths and bind
matrices.

Preview representative poses in a separate action or checkpoint before baking
the full clip. Check root motion, foot contact, joint bends, twist distribution,
and deformation. Test suspected causes against the motion. In one arm study, the
largest discarded translation looked responsible, but comparing animated segment
directions with rest directions ruled it out.

Keep source actions and target rest data intact. Confirm the baked action, slot,
and NLA playback, then check [exported clips](export.md#animation-acceptance)
for runtime delivery.

## Sources

- [Blender armatures](https://docs.blender.org/manual/en/latest/animation/armatures/index.html)
- [Blender normals](https://docs.blender.org/manual/en/latest/modeling/meshes/editing/mesh/normals.html)
  for face orientation and custom-normal behavior when deformation exposes
  defects.
