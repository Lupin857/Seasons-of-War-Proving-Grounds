# Oasis tabletop · graybox 3

Revision 3 keeps all eleven joint centerlines from revision 2. Each interior edge extends 0.004 units toward its neighbor. The gap is 0.006 and each rounded shoulder is 0.008. The combined width seen from above drops from 0.062 to 0.022, about 1.9% of a card width. These are trial dimensions. Keep all top heights, the outer footprint and the three bevel segments unchanged. Compare the narrow joints at both gameplay distances and low angles. Reject a continuous orange highlight or a heavy dark stripe.

Blind review of the first build found a joint touching the right end of the round indicator near pixel 130 in the 1200-pixel view. Revision 2 moves the joint between boards 04 and 05 from X −9.40 to −8.94. The gap remains 0.014 and the outer footprint stays fixed. Check the indicator again in both aspect ratios.

The player should see the parchment settle on a cared-for antique walnut work surface. On the populated board, the wood should recede behind the cards. The choice of twelve broad, hand-fitted boards is a proposal for this test. The designer has approved the workflow trial and the satin wood direction. Geometry still needs approval.

## Reference gallery

- [Demeo gameplay overview, around 0:47](https://www.youtube.com/watch?v=hqh3X9MCXPo&t=47s) shows a warm wooden rim secondary to brighter pieces. Keep the outer wood quieter than the playable area, even in motion.
- [Godot Forward+](https://github.com/godotengine/godot/blob/master/servers/rendering/renderer_rd/shaders/forward_clustered/scene_forward_clustered.glsl) passes roughness into lighting. Keep grain response in the material. [Filament](https://github.com/google/filament/blob/main/libs/filamat/include/filamat/MaterialBuilder.h) separates specular antialiasing from polish. Check for bright moving speckles before accepting a sharper finish. No new antialiasing pass was added.

- [Explorer’s Table, Blender Artists](https://blenderartists.org/t/explorers-table/580957) · Follow the way a low light picks out individual eased shoulders while the paper shadow runs across multiple boards. Keep the joints tighter for Oasis.
- [The Flint Project, Blender Artists](https://blenderartists.org/t/the-flint-project/1550394) · Look at the quiet expanse of wood below the charts and how the shadows establish one supporting plane. Keep the game margins clear of decorative props.
- [Pirate Table, Superhive](https://superhivemarket.com/products/pirate-table) · Compare the isolated map and its uneven edge shadow. Judge whether the wood feels solid even with no extra objects.

## Measured views

Use [parts.json](parts.json) as the dimensions for this trial. The live footprint comes from [tabletop.gd](../../godot/map/tabletop.gd) and the 1.162-unit card width from [layout.gd](../../godot/map_lab/layout.gd). Joint sizes, thickness and offsets are design choices in game units.

- **Plan view.** Center the 56 × 34 top at the world origin. Each listed pair of X limits already includes trimming for the joint. Every plank extends from Blender Y −17 to +17, along Godot Z after export. Widths are roughly four cards. Avoid equal subdivisions and align no seam directly on the centerline.
- **End view.** Each plank spans Blender Z from −0.36 to its own top. The backing touches their common bottom and covers the complete plan. Ease shoulders with the listed bevel, preserving the straight, narrow opening into each joint. Nothing crosses above Godot Y 0. Preserve the existing gameplay plane and input coordinates.
- **Side view.** Use continuous boards. Keep the long profile level for the first test so we can isolate the effect of the shoulders, height offsets and joints. No legs, trim, metal, oversized cracks or sculpted scratches.

## Review before texturing

1. Verify footprint, limits, clearances, contacts and scale independently in the specification and the exported assembly.
2. Compare flat and modeled neutral surfaces using a fixed Godot camera, lighting and exposure. Use the actual opening at about 1.02 seconds and the settled board. Judge at gameplay size first. Check across both side margins at 16:9 and ultrawide. A shallow oblique inspection can expose construction errors hidden overhead.
3. Ask fresh reviewers to identify the more convincing support, cite visible evidence and locate distractions. Reject visible holes, hovering parchment, clipping, heavy stripes or regular bright seams that could pass for route markings. If a reviewer can only see the improvement in the oblique inspection, revise or simplify it.
4. Obtain designer approval for the graybox. Reserve walnut grain, subtle longitudinal sheen, isolated wear and material baking for the material pass. Keep the existing live surface until the textured result passes separate review.
