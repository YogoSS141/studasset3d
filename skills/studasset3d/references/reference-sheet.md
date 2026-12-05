# Generate a reference sheet

Use this workflow for **Generate a reference first**. Start with the subject and requirements. Adapt the [English voxel prompt](style-prompts.md#voxel) for the concept. Show the intended [stud finish](../SKILL.md#use-the-stud-reference) when it applies.

## Standard format

Use the [Voxel English Bulldog concept sheet](../assets/voxel-bulldog-concept.png) as the default visual template for every generated reference sheet. When the image tool accepts input images, attach the bulldog sheet and explicitly identify it as the layout reference. Take the subject, palette, geometry, and proportions from the brief or the subject reference.

Use a 3:2 landscape PNG, preferably 1536 × 1024. Match the template's warm off-white background, dark navy uppercase sans-serif labels, thin slate panel dividers, and generous padding around each view. Keep the background treatment consistent across panels. Render flat voxel faces and clear stepped silhouettes with soft neutral lighting. Use English for all labels.

Follow this panel order and hierarchy.

1. **Header.** Place the subject name and `3D CONSTRUCTION REFERENCE` on the left. Put dimensions on the right when the brief provides them or they can be measured. Label estimates `APPROX.` and omit unavailable values.
2. **Primary row.** Put `THREE-QUARTER VIEW` on the left and `SIDE VIEW (PROFILE)` on the right. Give both views equal space and show their full silhouettes.
3. **Orthographic row.** Arrange five smaller panels from left to right as `FRONT VIEW`, `TOP VIEW`, `REAR VIEW`, `BOTTOM VIEW`, and `DETAIL CLOSE-UP`. Adapt the close-up to the feature that helps the build most, such as `HEAD CLOSE-UP`. Match scale between orthographic views where practical.
4. **Bottom row.** Put `CONSTRUCTION SILHOUETTE` on the left, using a simple gray grid-aligned block diagram. Put `COLOR PALETTE` on the right with labeled swatches and the matching hex codes. Add proportion marks to the construction diagram when dimensions are available.

Use the [Plesiosaurus reference sheet](../assets/reference-sheet-layout.png) to see the format applied to a different subject. For a separately requested three-quarter image, use the same 3:2 canvas, background, header, and thin border with one large `THREE-QUARTER VIEW` panel, as shown in the [Plesiosaurus companion view](../assets/plesiosaur-three-quarter.png).

## Review and use the sheet

Before sharing, compare the output with the template and the subject brief. Check the aspect ratio, panel order, label spelling, palette, and margins. Verify the views depict the same design and pose, with consistent proportions and part counts where those parts are visible. Keep essential shapes inside their panels. Regenerate inconsistent or unclear views before modeling. Treat the construction diagram as a guide and verify the actual mesh topology during the build.

Show the reference sheet before building. Continue in the selected 3D tool using the sheet unless the user requested the sheet only or asked to review it before modeling. When the user asks to review first, wait for their direction. If generation is unavailable, report the limitation and keep the user's reference choice pending.
