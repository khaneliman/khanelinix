# Character construction

## Choose the starting surface

For an accepted character, edit its existing topology. For a new humanoid,
prefer a licensed base with concentric eye and mouth loops and clean quad flow.
Candidates include
[Blender Studio Human Base Meshes](https://download.blender.org/demo/asset-bundles/human-base-meshes/),
[MakeHuman or MPFB core assets](https://static.makehumancommunity.org/about/license.html),
and thebasemesh.com. Verify the specific asset's license, especially for
community additions. Check eye scale, lid construction, neck termination, and
proportions against the reference before fitting anything.

When a cast must share weights, UVs, garments, or deformation fixes, preserve
vertex order and connectivity. Store identity changes as position deltas from
the base. Shared topology need not imply shared proportions.

## Reshape an accepted mesh

Work from the last kept checkpoint with a short list of local edits. Reserve
global parameters for proportion changes. If a defect appears, bisect the edit
list before repairing the visible symptom: a cheek inflate can reach a lip
corner.

- **Placement:** Grab the feature's loops. Give the part that must move as a
  unit full weight, then taper to zero at the first loop that must stay fixed.
  Freezing the next ring too soon digs a trench. Check selection markers on both
  cage and evaluated surface; a concave cage can hide them.
- **Selection:** On a regular quad strip, continue a rim or jaw loop along the
  edge sharing no face with the incoming edge. Stop at poles or ambiguous
  branches and check correspondence before continuing.
- **Width:** Scale only the wrong axis about the intended pivot. To narrow a jaw
  without dragging central features sideways, increase weight with distance from
  the midline and exclude ears. End the taper at a natural boundary, not
  abruptly at ear height.
- **Symmetry:** Keep mirrored masks from overlapping at the midline or their
  lateral offsets can cancel while vertical offsets double. Multiply the signed
  inset by the side sign and weight; `copysign(inset * w, side)` discards the
  inset's sign.
- **Relief:** Relax smooths existing relief but can flatten a saddle such as the
  nose root. A nostril shelf seen edge-on is a contour, not a crease; turn the
  plane or remodel the loop. Fit cheeks, brow, sockets, and lips to the subject
  rather than reusing adult relief on a stylized child.

When sliding an ear over a curved skull, project the transition band back onto
the original skull to prevent a bump. Restrict the projection to the intended
surface. Do not project away a deliberate volume change.

## Protect lips and lids

A sealed line can be separate shells touching. Normal displacement can part
coincident vertices with different normals. Move paired points together or mask
the seam out; smoothing across it can also open a gap.

Compare close pairs before and after on both the cage and subdivided mesh. Use a
spatial index such as a KDTree at several tolerances relative to local spacing.
Inspect where new pairs appear: one head had none on the cage and 34 after
evaluation. A count alone cannot distinguish a fold from intended contact.

## Fit the eyes

1. When resizing the whole eye, scale the globe and surrounding lid region
   together about the front cornea point to preserve contact. When resizing only
   the iris, scale in its own plane about its fitted center and recheck depth.
   Scaling about the globe center can lift it off the surface.
2. For integrated lids, shape the aperture loops and raise a shallow fold above
   the margin. A separate tube can read as an attachment. On a closed head
   without boundary edges, trace the visible opening with front-view rays that
   hit the globe before the head.
3. Check margin clearance around the evaluated globe, not an ideal sphere. A
   rescaled or faceted globe can cut through one lid sector while others fit.
   Distinguish hidden socket floor from visible lid skin. Check profile and any
   required blinks or gaze changes.
4. If a stylized iris dish catches the wrong highlight, test a rougher surface
   with painted iris, pupil, and catchlight. Gate a radial mask to the front of
   the eye. Paint can change the highlight, not the shape seen in profile.

## Block in hands and other small parts

Build separate digits where gaps must read. For a broad palm, bevel a near cube
before flattening it; use `bmesh.ops.bevel` with `affect='EDGES'` and
`clamp_overlap=True` rather than beveling vertices alone. Taper one mass to
avoid stacked steps and carve recesses where needed.

For a voxel union, overlap primitives enough to avoid beading, stagger aligned
facets, and keep voxel size below the narrowest gap. Inspect after smoothing
before increasing resolution. Keep part generators parametric and scoped to
their own collection.

Example starting points from small-part studies, not defaults: sphere centers
spaced about 0.3 radii apart avoided beads, 0.8 mm voxels preserved 2.5 mm
finger gaps, and increasing Smooth iterations from 6 to 22 cleared rings on a
test cylinder. Recheck gaps and volume on the actual part.

## Hair, beards, and fur

Block in hair before judging skull width. For solid locks, join a front sheet to
a reversed back sheet with a rim strip. A simple face offset can leave serrated
edges. Check the closed volume in profile.

- Vary inset and wall thickness with local head thickness, measured with inward
  rays. Deep offsets can cross in concavities; shallow ones can break through
  ears. Route the hairline around thin flanges.
- When expanding a cutout, exclude vertices supporting visible hair. Pin offset
  weights to zero along the rim and ramp them back over adjacent rings so
  smoothing does not lift the edge.
- For directional fur, project direction `d` onto the tangent plane of unit
  normal `n`: `t = d - n * dot(d, n)`. For straight down this is `d + n * n.z`.
  Check for older curve layers when replacing a groom.

## Refit junctions and attachments

- Taper a sculpted stub along the limb axis and match the socket to its end
  radius and center. Collapsing the tip to a point can flare the junction.
- If separate surfaces are acceptable, a neck sleeve can cover the body's open
  rim and narrow into the jaw. Inspect the overlap through motion. For a
  continuous deforming surface, [bridge the rims](mesh-surgery.md) instead of
  hiding a gap.
- Check projected paint, hair, lashes, garments, and accessories after a
  reshape. Refit only what is in scope. For a lid-only edit, flag a displaced
  lash object rather than silently moving it. Deform fitted surfaces with the
  body, move rigid pieces as units, and check the
  [rig and bind relationship](rigging.md) wherever proportions changed.
