# Oasis · The Bazaar

This folder contains the standalone Godot preview of Oasis. The browser game lives at the repository root.

Open project.godot with Godot 4.6.2. Press F6 on shop.tscn or F5 to run the Shop. The project uses GDScript and the Compatibility renderer. Web and Windows export presets are included.

## Play

Shop, Mobilize, Battle, and the inspector render the same rounded card stock. Overlapping cards in Mobilize reveal the print beneath. Compact spaces clip the print while keeping its width. Battle flips turn the physical card, including its back and edge. On the Shop table, a hovered card lifts straight above its slot and tilts toward the camera around its own center. Hover begins over the printed slot and remains active over that slot or the lifted face. Pressing and dragging grips the card where you picked it up.

Scroll toward a card or pinch to zoom the camera up to 5×. Middle-click, Home, or 0 restores the full-table view. Click a market card to read the print and rules at inspection size. Drag an offer to your row to buy it. Releasing elsewhere or pressing Escape returns it. Click your Deck or Bought This Shop to fan its cards out from the pile. Click a card to inspect it. Escape or a click outside the inspector returns it to the fan. Dismiss the fan to return to the table. Drag an owned card to the discard pile to sell it. In Raid, eligible stacks can move between Attack and Defense. The top-left game menu also contains Piles & actions, match setup, and sound controls. A local match saves after each accepted action.

After both players pass, Mobilize opens with owned units in purchase order for the first formation. Arrange the fighting order, assign gear and tokens, and lock in to battle. Later rounds restore your formation. Standard offers a choice of three, four, or five points to win. In two-player games, pass the device privately for each formation. In Raid, both players mobilize again for the counterattack before play returns to the Shop. Battle playback includes individual steps, automatic playback, and a final result. Local saves resume the current phase. The game menu has a Reduce motion setting.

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
- map_rules.gd owns Map vs. Rival (map_catalog.json holds its card and battlefield values, built from Brian's Tiered Shops sheets: Oasis-Tier-1/2/3 and Oasis-Support-and-Gear). Each match deals three of the eight battlefields at random, in random order; battlefield effects follow the card, not its slot, and the center slot scores one extra point. Players start with 2 water and no units, then draft four Tier 1 cards in snake order (first player, other, other, first). There is no income: Produce gives 2 water plus Produce effects. Units fill three tier decks (unlocked by upgrading); a Shop draws 5 from an unlocked tier and has 2 buys. Support and gear share one tierless deck that is never drawn: four of its cards lie face up and are offered in every Shop, a bought card is replaced at once, and at round end the unbought four go under the deck and four new cards are dealt. Shop cards have the copies their sheet lists. Moisture Harvester has its own unlimited pile, open in every Shop once a deck is drawn. Defeated units return free at the start of the next round, or a Mobilize on your own base readies them that round. Drifter tokens added to your hand join any battle you fight from the lineup bench. The rival is map_rival.gd with map_search.gd, map_moves.gd, map_ai.gd (imagined player) and map_eval.gd; docs/ai.md explains it. tools/map_sim.gd plays rival matches headless in bulk and tools/map_fit_eval.gd refits map_eval.json.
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
    godot --headless --script tests/map_cards_test.gd
    godot --headless --script tests/map_rival_test.gd
    godot --headless --script tests/map_rival_screen_test.gd
    godot --headless --script tests/map_golden_test.gd
