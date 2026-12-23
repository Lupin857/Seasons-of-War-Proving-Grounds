# Oasis · The Bazaar

This folder contains the standalone Godot preview of Oasis. The browser game lives at the repository root.

Open project.godot with Godot 4.6.2. Press F6 on shop.tscn or F5 to run the Shop. The project uses GDScript and the Compatibility renderer. Web and Windows export presets are included.

## Play

Shop, Mobilize, Battle, and the inspector render the same rounded card stock. Overlapping cards in Mobilize reveal the print beneath. Compact spaces clip the print while keeping its width. Battle flips turn the physical card, including its back and edge. On the Shop table, a hovered card lifts straight above its slot and tilts toward the camera around its own center. Hover begins over the printed slot and remains active over that slot or the lifted face. Pressing and dragging grips the card where you picked it up.

Scroll toward a card or pinch to zoom the camera up to 5×. Middle-click, Home, or 0 restores the full-table view. Click a market card to read the print and rules at inspection size. Drag an offer to your row to buy it. Releasing elsewhere or pressing Escape returns it. Click your Deck or Bought This Shop to fan its cards out from the pile. Click a card to inspect it. Escape or a click outside the inspector returns it to the fan. Dismiss the fan to return to the table. Drag an owned card to the discard pile to sell it. In Raid, eligible stacks can move between Attack and Defense. The top-left game menu also contains Piles & actions, match setup, and sound controls. A local match saves after each accepted action.

After both players pass, Mobilize opens with owned units in purchase order for the first formation. Arrange the fighting order, assign gear and tokens, and lock in to battle. Later rounds restore your formation. Standard offers a choice of three, four, or five points to win. In two-player games, pass the device privately for each formation. In Raid, both players mobilize again for the counterattack before play returns to the Shop. Battle playback includes individual steps, automatic playback, and a final result. Local saves resume the current phase. The game menu has a Reduce motion setting.

## Map Lab

The private [Windows playtest](../docs/playtesting.md) adds F8 screenshot feedback and F7 text chat to this scene. Its export uses Forward+ and keeps local reports outside the release packages.

Choose **Map Lab** from the startup menu, press F6 on `map_lab/map_lab.tscn`, or run `godot --path godot -- --map-lab` from the repository root. The lab opens the regular Map game with a reproducible round-two position and two of your four orders already placed. The game screen, inspector, drag handlers, opponent, market, formation, battle and scoring all run normally.

![Map Lab planning view](../docs/map-lab.webp)

* Drag an order onto a valid destination, or inspect an order and choose its destination. Click a location to inspect it. Click your own face-down army to fan out its cards. Hover over a pile or order for its count. Use the cards icon beside the water counter for Holdings. A gold rim marks an order you can resolve.
* Bases connect to Pipe Spigot and Namak River. Mobilize from an outer battlefield to reach The Ribs. Pack Beasts follows the same routes.
* Use **Game** to reset the three-unit or five-unit position, start a fresh Map match, or leave the match. The lab preset only changes starting state.
* The desktop layout uses the tabletop. Compact windows and the shopping phase use the regular compact or market layout. The desktop and web builds include the original parchment, walnut tabletop, red rival mat and blue player mat in `art/map/table`. Dropping replacement textures on the desktop board saves their paths locally.

The Map catalog uses the December 22 deck in `art/map/dec22`. Permanent Moisture Harvesters, tokens and standard orders retain their existing prints. Other game modes use their own balance. Run `godot --headless --script tests/map_lab_test.gd` and `godot --headless --script tests/map_abilities_test.gd` from this directory to check the preset and changed ability timing.

## Table Lab

Open the game menu and select Table Lab. In the web export you can also add `?lab=1` to the game URL. Switch between Shop, Mobilize, and Battle, reroll a layout or reuse its seed, and set the roster size and equipment. Replay the Shop deal or purchase, or replay the entrance of the current phase. The Phase motion tab adjusts animation timing and toggles animations, Battle ink, ability notes, and sound. Tilt has separate settings for facing the camera, banking left and right, tilting into depth, and pitching forward and back. Lighting and shadow sliders apply immediately. Replay a flight to see changes to its timing and path.

Name a preset and click Save to use it in the regular Shop and on your next launch. Copy exports settings as JSON. Show JSON and Apply JSON let you load a preset from another browser or desktop. The lab uses its own match state and returns you to your game on exit.

## Project layout

- shop_rules.gd owns the match state, ordered supplies, offers, ownership, and legal moves. It runs without scene nodes.
- card_stock.gd builds the common card mesh and print materials. Cardboard faces drawn from game data live in art/printed. card_print_view.gd renders that same stock for the screen layouts and for Battle flips.
- catalog.json contains the source game's card definitions and display names.
- table.tscn contains the Camera, Sun and WorldEnvironment. Adjust the Sun energy or environment ambient light in the Godot Inspector.
- table.gd coordinates gestures, piles, and the timing of the visible Shop. table_pieces.gd builds the tabletop meshes and materials.
- shop_fan.gd lays out and animates opened piles. card_inspector.gd handles the enlarged face, its details, drag actions, and return to its source.
- shop.gd connects the Shop to its controls, local save, and opponent. The rules accept the purchase once. The table animates payment, landing, and refill in order.
- mobilize_draft.gd and mobilize_screen.gd handle formation editing. battle_rules.gd resolves combat, battle_flow.gd handles scoring and progression, and battle_screen.gd presents the replay.
- rival_formation.gd runs the original browser Shop and formation searches from rival/. Match setup offers nine strengths and defaults to Quick. The Windows export includes QuickJS-NG v0.16.2 (MIT, rival/LICENSE.txt). Web runs the same modules in a worker.
- tests contains regression checks and comparison fixtures from Oasis revision 16c25a5.

The original Oasis artwork is included for this recreation. The Water sounds use the existing game's Kenney RPG Audio recordings (CC0).

## Checks

From the project folder:

    godot --headless --script tests/shop_rules_test.gd
    godot --headless --script tests/compare_shop_actions.gd
    godot --headless --script tests/compare_openings.gd

    godot --headless --script tests/pile_fan_test.gd
    godot --headless --script tests/caravan_interaction_test.gd
    godot --headless --script tests/inspector_test.gd
    godot --headless --script tests/card_motion_test.gd
    godot --headless --script tests/mobilize_test.gd
    godot --headless --script tests/battle_rules_test.gd
    godot --headless --script tests/battle_flow_test.gd
    godot --headless --script tests/rival_test.gd
    godot --headless --script tests/phase_lab_test.gd
