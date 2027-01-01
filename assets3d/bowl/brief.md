# Water bowl study 2

The designer approved shape and finish A. Use the lower-left photograph for its wide mouth, curved flaring wall and rounded base. Take the warm brass finish from the lower-right photograph. Shallow uneven hammer marks should break up the reflections across the walls. Keep the thin lip polished and add fine polishing scratches. Avoid a stepped collar, embossed trim and diamonds. The proposed profile is an estimate. The private baseline is .playtest/rubbed-bowl-saved.png, right.

## Orthographic fit

Work in fractions of the existing diameter. Preserve the 1.000 width, 0.402 overall height, 0.0675 floor level and 0.584 flat floor diameter. The approved lip spans 0.013 per side, roughly 1.4 pixels on a 110 px bowl. Keep an unobtrusive flat contact disk under the rounded base. The upper flare trades some of the near-vertical reference silhouette for the original footprint and coin fit. Evaluate it in profile before approving.

Match the water_pile.gd wall_height geometry through radius 0.413. At that radius the contact surface reaches 0.272474. The nominal coin reach is 0.305 + 0.102 = 0.407. Separation can move coins after the radial clamp, so check every moving coin against the actual wall in a crowded shake. The upper flare must stay outside the old contact envelope. If a visible gap opens under a coin, revise the flare. Keep count, shake hit area, local coin transforms, redraw behavior, opening clock and shared pile model intact.

## Verification

Have a fresh inspector check the dimensions, wall thickness, join tangents, contact curve and UV seam before building. Use a single neutral gray material for both shapes. Compare both seats at 1920 × 1080, ultrawide and a low oblique angle using the same camera, seed and lighting. Check the 80 and 145 px size endpoints, floor and lip visibility, count alignment, shadow contact and coin containment at 0, 2, 5 and 28 tokens. Check arrival wake, repeated shakes, rewind and skip with map_water_pile_test.gd and rendered captures.

After separate graybox approval, place subtle hammering in a continuous tangent normal field. Preserve the existing XZ contact coordinates, use arc-length UVs for fine brushing and keep the seam away from the primary view. Inspect highlights under two light directions in motion. Require independent blind comparisons and final approval before live replacement.

## Material study

Place 1024 square brushed and hammered PNGs in .playtest/bowl-stock/source-3.png and source-4.png respectively. Run pwsh -File assets3d/bowl/bake.ps1 then .\tools\test-map.ps1 -Rendered -Script res://tests/bowl_material_study.gd from the root. The height field estimates relief from filtered lightness. It cannot recover physical depths. Only the derived normal affects relief in this swatch. Start with normal scale 0.65. Check the curved surface separately after graybox approval.

Preflight found a 26.6 degree tangent mismatch at the lip. Revision 2 blends both shoulders into vertical arc endpoints. The independent mesh check passed. Keep the original contact curve and test separation under crowded shakes.

The approved walls use 75% of the 0.65 sample strength (0.4875).

## Production A

Use the checked GLB as godot/art/map/table/water-bowl.glb. Copy the four baked maps (albedo, normal, roughness, metallic) as bowl-*.png in the same directory. Keep mesh compression and automatic LOD disabled to preserve the rim, contact coordinates and arc-length UVs. Run tools/test-map.ps1 -Script res://tests/bowl_live_test.gd -Rendered after import. This test uses production assets in the Map fixture. Its hidden window cannot certify fullscreen performance.

The offline Cycles exporter still approximates the old bowl color and projection. Revisit its UV2 and shader conversion before using Cycles as a bowl color reference.
