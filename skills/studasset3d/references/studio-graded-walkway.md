# Place a walkway over a slope

Use the [graded walkway helper](../scripts/preview-graded-path.luau) for a straight run made of level sections, ramps, and stairs. Coordinates describe the top surface along the centerline. Choose a broad collidable support under the whole route. It can be a Part, a Model, or Terrain. Leave room for the deck thickness above that support.

~~~luau
local spec = {
    name = "Garden Ramp and Stairs",
    support = workspace.GradedSupport,
    width = 7,
    sections = {
        {kind = "Flat", from = Vector3.new(0, 1, 0), to = Vector3.new(8, 1, 0)},
        {kind = "Ramp", from = Vector3.new(8, 1, 0), to = Vector3.new(20, 3, 0)},
        {kind = "Stairs", from = Vector3.new(20, 3, 0), to = Vector3.new(31, 5, 0), steps = 5},
        {kind = "Flat", from = Vector3.new(31, 5, 0), to = Vector3.new(39, 5, 0)},
    },
}
local preview, findings = previewGradedPath(spec)
~~~

The previews show the proposed grade and mark failures in red. Check gaps or excessive height at seams, ramp angle, step height and tread depth, support at the middle and across both sides, and parts intersecting the walkway volume. The defaults allow risers and seam changes of up to 0.6 studs, treads of at least 1.2 studs, and ramps up to 25°. Supported clearance below the walkway can be tuned with `maxSupportGap`. The helper expects all sections to face the same way. Use a level landing and a separate run to turn, checking that the runs share a usable edge.

Wire `previewGradedPath` to the [path toolbar](studio-path-grid.md#add-studio-toolbar-buttons), then use **Preview Path** and **Assemble Path**. Passing `"apply"` rechecks the current scene and places the walk as one Undo action when clear. A failed check returns `nil, findings, preview`. `"clearPreview"` removes the preview. The placed decks use collidable Plastic Parts with square studs on all faces.

Test the preview with an offset stair seam, a missing support, and a riser exceeding the configured height. Under Play Mode, send an avatar up from the lower landing without jumping and check that it crosses the ramp, takes the treads, and reaches the upper landing. Repeat downhill if the route is bidirectional.
