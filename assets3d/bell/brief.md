# Service bell study

The player should recognize a pressable service bell before reading the action legend. Keep the existing circular hit area and moving plunger. Leave the action text plate untouched.

Borrow the first designer photograph's flared skirt, rounded shoulders, turned mushroom button and warm cared-for brass. Follow the second photograph for the open interval above the stepped foot, estimated at 6% of foot diameter. Avoid mirror gold, applied dots, sculpted petals and painted dark bands. Match the bowl's hammered and brushed maps after gray approval.

The foot diameter of 2 and travel of 0.18 are stage measurements. Remaining proportions are estimates. Compress the reference's tall stem to fit the 2.87 square orthographic bell stage in table_bell.gd while retaining a distinctive neck. Expose a recessed shelf outside the rim to carry the separation into steep board views.

Compare equal gray materials in the actual stage at ordinary and wide aspect ratios. Check crest clearance and press motion, a visible foot with continuous contact, one coherent shadow and an open gap in a lower oblique view. Keep live integration separate until approved.

Revision 2 addresses the white shelf and floating appearance. Widen the central support under the dome, deepen the annular well and expose a rounded deck edge. Measure the gap to the shoulder crest. The recessed floor retains 0.086 thickness. Evaluate with the same directional self-shadow on both versions.

## Brass review

Use Blender in a hidden background process with factory settings. Run `build.py` for the private study and add `-- --stage` to stage the approved geometry under `godot/art/map/table/service-bell.glb`. All three nodes share a neutral placeholder. The Godot material overrides bind the bowl's four existing maps. This avoids duplicating textures in the GLB.

Run `reference.py` separately for the private Cycles render under `.playtest/bell`. Its softboxes test the finish independently from the game's environment. Only the base color uses sRGB. The tangent normal map is OpenGL-oriented in Blender. Godot flips the green slope to account for the exported V direction. Both projections use one tile per diameter down the profile, rounded to whole wraps around each part. The shoulder and foot take three wraps and the button takes one. Check the transition to the planar projection over the crown and the rear seam under moving light. Cycles resolves interreflection directly, while the game's shader approximates cavity attenuation.
