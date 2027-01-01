# Merchant roll | graybox 01

## What the player should recognize

The supplied Midjourney image shows a quiet green field held open by two narrow side rollers, with a slim bound edge and four finely finished end caps. Borrow the proportions of the details, open center, uninterrupted border and restraint. In the final finish use emerald velvet with subtle pile, dark winding surfaces and polished brass accents. Reserve all material work for approval. No subdivisions, inset holes, exposed fasteners, decorative wells or repeated ornaments.

The gameplay footprint is taller than the reference. The image is roughly 2.5 to 1 and the gameplay surface measures 1.74 to 1. Retain the two real stock rows, 1.40 card ratio and price room. Stretching the print or squeezing two rows into one would make the shop harder to read. Gray clay tones in the study distinguish parts only.

## Measured fit

The source is the live layout in godot/map/merchant_view.gd plus the local output of godot/tests/merchant_case_preview.gd. Its 1920 by 1080 near-seat fixture placed the lining center at (0, 2.780779, -0.875545) and scaled X, Y and Z by (0.993463, 0.993463, 0.993459). Use its live transform calculation at other sizes. The nine measured card centers and fitted bounds are in parts.json in Godot coordinates. Four upright public cards occupy the middle of the six lower slots. The stock and Harvester piles keep their measured places at either end. Preserve the three price groups already mounted on the shop surface. No extra prices or cards are baked into the GLB.

## Motion plan

Dock on the left to clear the bell. The right roller leads. At rest show only the leading roller and a thin edge of the cloth. Keep the public cards upright in the same order and translate them as a single row with the pull. Release reverses that travel. During a purchase, continue the pull and reveal the additional deck stock as more lining unfurls. Keep the pile contact plane flat during the gesture. Animate cloth close to the winding surfaces only. The unused row lives off the visible area during inspection. A short ripple is optional. Neither the gesture nor card presentation may select an offer. This asset describes the fully extended state and articulation anchors. Runtime behavior and interaction remain separate.

## Approval tests

Compare the neutral form with the existing tray at 16:9 and ultrawide in the actual camera. Check both player orientations, card outlines, all coins, bell clearance and near-edge projections. Reject if the leading roller clips cards, the cap floats, the roll looks like rigid rails, or a card rotates or changes identity during the peek. Check oblique views for thickness, actual rolled returns and resting contact. Fit tests do not confer approval.

