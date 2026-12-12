# Artwork-driven visual iteration

## Choose a view that can settle the question

- **Form:** Use a fixed multi-angle clay sheet to expose flat planes, pinching,
  and asymmetry. A useful Workbench setup is Studio light, Single color, cavity
  enabled with type Both, shadows, and the Standard view transform. Restore
  presentation settings afterwards.
- **Likeness:** Use soft neutral light and simple colors with the target's hair
  mass, iris and brow contrast, lips, skin tone, and expression. A bald clay
  head omits identity cues. Temporary paint is not a runtime material.
- **Material:** Compare the lit result with the same geometry in clay. Trace the
  active Material Output: a linked Base Color overrides the socket value. Check
  lighting, exposure, color management, and subsurface scattering before
  resculpting. Sample matching patches in the images, not a shader swatch
  against a lit illustration.
- **In-game readability:** Include the asset at gameplay size. A close-up can
  explain a problem that the intended camera never shows.

For a blank or misleading render, confirm file, scene, frame, view layer, and
render visibility first. Check camera framing and clipping, lights, world,
engine, and compositor. A visible viewport object can be hidden from render.
Inspect the actual output, including alpha and crop, before editing geometry.

## Align the comparison

Use the best available evidence. If a face occupies only a few pixels, work on
the silhouette, not the eyelids. Seek a closer view only when that detail
matters and cannot be resolved. For a new reference sheet, prefer one subject,
matched scale and pose, labelled directions from the subject's perspective,
orthographic front, profile, and back views with common guides, and a flat-color
view without cast shadows.

Check a generated sheet against itself: use a pocket or hair part to verify
facing, check drawn landmarks against printed guides, and look for a slight turn
toward the viewer. When views disagree, identify which governs the feature. Do
not distort a mesh to fit incompatible projections.

For an orthographic panel, match scale and position on two stable landmarks
outside the edit and test a third. For example, when changing the hair, use
pupil spacing and check the chin, not the crown. For a perspective image, match
viewing angle and camera distance before adjusting the lens for framing. Treat
depth hidden in a single view as inferred.

Lock the camera numerically; auto-framing on changing bounds can hide the edit.
Hold pose, lighting, exposure, color management, and unrelated materials fixed.
Share the setup between live and background renders. Hide rig overlays. Place
reference, previous checkpoint, and candidate side by side at the same crop and
scale. Use a half-opacity overlay to locate offsets.

Before acting on an offset:

- Check that the crop does not cut the contour. Compare a transparent silhouette
  to distinguish a face edge from a shading boundary.
- Compare like landmarks: visible cornea rather than eyeball center in profile,
  hair mass rather than bald skull, head proportions independently from total
  body height.
- Inspect ambiguous regions up close. A dark threshold can merge lashes, lid,
  and iris. Use exposed skin to locate a collar opening, not the dark piping.

## Make one correction, then inspect it

1. Name the largest mismatch in scope and what would count as a fix, such as a
   continuous hem in a crouch. Reproduce it in the current file. For a garment
   fault, check the [body in the same pose](rigging.md) first.
2. Fix large masses and placement before local relief and detail. Make one
   coherent change at the scale the comparison supports. Moving an eye may
   require its socket and lids; do not regenerate the character for a lid
   adjustment. Respect explicit edit boundaries and report any changes to
   surrounding features. If construction itself failed, explain what needs
   rebuilding and protect accepted regions.
3. Save the step and its edit list separately from the previous checkpoint.
   Inspect the cheapest decisive evidence first: reload and sample a black
   texture before rendering the character, or inspect posed surfaces before
   adding folds.
4. Compare the affected view with the reference and previous step. State
   **better**, **unchanged**, or **worse**, with the visible reason. Keep an
   improvement only after checking adjacent features and relevant angles or
   motion. Revert a regression to the last accepted step.
5. If unchanged, check that the edit reached the visible surface: verify the
   object, helper version, selection, falloff, and measured displacement. If it
   landed but did not help, revisit the cause or construction instead of
   repeating the same tweak. Honor any retry limit across checkpoints.

Check the whole subject against the reference and round start as changes
accumulate. Local improvements can drift into caricature. After silhouette,
construction, and deformation hold, refine supported details such as collar and
pocket thickness, seams, folds, pattern direction, roughness, and weave.

## Decide what remains open

Fix obvious mismatches directly and show before and after. Reserve variants for
a genuine style or identity choice. Put distinct options beside the target on a
labelled sheet at matched scale. Ask which reads closest, including "none". If
none fit, change direction rather than refining a rejected option. The user
judges likeness. A self-check is not approval.

Use measurements to locate a defect, not to score likeness. For example, compare
per-row silhouette widths on the panel and a `film_transparent` render at
matching scale. Check whether arm spacing, trousers, or feet account for a width
difference before widening the torso. See
[measured examples](visual-iteration-evidence.md) for cases where alignment or
numerical scores reversed a visual judgment.
