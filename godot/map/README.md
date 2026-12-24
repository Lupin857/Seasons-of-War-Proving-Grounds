# Oasis Map architecture

Start at [map_rules.gd](../map_rules.gd). Each instance represents one match. A **command** asks it to change the match. A **query** asks what is true right now. Try following one drop from the screen into the engine.

```mermaid
sequenceDiagram
    participant UI as Map screen
    participant Game as Map rules
    participant Orders as Order rules
    participant Match as Game state
    UI->>Game: Can I place Mobilize here?
    Game->>Orders: Check current state
    Orders-->>UI: Preview through game
    UI->>Game: Submit drop with player and field
    Game->>Orders: Place order
    Orders->>Orders: Recheck legality
    alt Legal
        Orders->>Match: Spend order, stack it, advance turn
        Orders-->>Game: Accepted
        Game-->>UI: Animate the committed order
    else Illegal
        Orders-->>Game: Rejected
        Game-->>UI: Leave the board unchanged
    end
```

The preview can go stale. A player may hover for seconds before dropping. Both calls use `can_place_order`, so changing one rule updates both paths. The animation reads the new top index with `size() - 1`.

## Where a change belongs

| Change | Start here | Check |
| --- | --- | --- |
| A new legal order destination | [order_rules.gd](order_rules.gd) | Preview and submission agree. A rejection leaves both hands and all stacks intact. |
| A purchase discount | [shop_rules.gd](shop_rules.gd) | Check exact payment, insufficient water and replacement at capacity. |
| Movement or adjacency | [movement_rules.gd](movement_rules.gd) | Check both origin and destination after a move. |
| Defeat and recovery | [board_state.gd](board_state.gd) and [round_rules.gd](round_rules.gd) | Test a Drifter and a regular unit. |
| Combat setup and surviving units | [combat_rules.gd](combat_rules.gd) | Shared combat resolution lives in [battle_rules.gd](../battle_rules.gd). |
| Produce bonuses | [card_effects.gd](card_effects.gd) | Test with and without the relevant support. |
| End of round, income or victory | [round_rules.gd](round_rules.gd) | Include a tied score at the target. |
| Card definitions and shared combat data | [catalog.gd](catalog.gd) and [map_catalog.json](../map_catalog.json) | Check name matching and replay a seeded match. |

## Who owns the data?

- [game_state.gd](game_state.gd) creates the players, board and random generator per match. Static rule functions receive that match explicitly. A simulation can use a second match without resetting the first.
- [player_state.gd](player_state.gd) creates player dictionaries and handles water changes. Treat state as read-only in the screen and AI. This is a coding convention. GDScript dictionaries remain mutable.
- The board shares the player rosters. For a deployed unit, `unit.at` is authoritative. The board derives occupants by filtering live units. A recovering unit is outside the live roster, so its last location cannot confer control. Formation order is temporary combat data.
- The screen owns pointer geometry, animation timing and input locks. The engine can run with no screen.

## Opening and Map AI

Each player starts with 2 Water. Players alternate free picks from four units drawn from the 1-cost deck. Each takes two units to Base. Drafting replaces the starting Drifters and skips purchase effects. Round boundaries carry Water forward without passive income. Produce, card effects and sales still pay out. The lab uses a prepared position. Choose **Game → New Map match** to test the opening.

[Map AI](../map_ai.gd) compares actions in [sampled worlds](ai_world.gd) that hide private information. [Search](ai_search.gd) simulates the strongest candidates using the match rules and [policy](ai_policy.gd). Treat win estimates as comparative scores until calibrated. Run [draft](../tests/map_draft_test.gd) and [search](../tests/map_ai_search_test.gd) tests before comparing openings with [seat-swapped matches](../tests/map_opening_smoke.gd).

## Recruitment and the shared market

[Market](market.gd) owns the shuffled decks, public row and temporary hand. [Shop rules](shop_rules.gd) checks prices, space, replacements and payment. [Merchant view](merchant_view.gd) presents the desktop tray and hand. [Shop view](shop_view.gd) provides compact controls. Both AI and human players call the same draw and buy commands.

On desktop, the blue gems under each deck show the unit price. The tray bell ends shopping. The bowls show Water and the counts remain exact above 28 tokens. The screen displays payment and card rewards separately after a successful purchase. See [payment tests](../tests/map_payment_test.gd).

During Shop, drag an eligible Base or recovery unit to its matching cost deck. A valid sale returns the unit to the bottom and awards 1 Water. Cancelled or wrong-deck drops leave the match unchanged. See the [sale tests](../tests/map_sale_test.gd). Adjust desktop motion in **F6 → Shop**.

```mermaid
flowchart TD
    A["Reveal Shop"] --> B["Pick a cost and draw two"]
    B --> C["Inspect, then pick any cost again"]
    C --> D["Draw two more"]
    D --> E{"Fence offers left?"}
    E -->|Yes| F["Buy one discounted card or pass"]
    F --> E
    E -->|No| G["Buy up to two units and one market card"]
    G --> H["Close, bottom leftovers and refill gaps"]
    H --> I{"Last order?"}
    I -->|Yes| J["Rotate the full row at scoring"]
    I -->|No| K["Continue with the same public row"]
```

- The Market button previews the shared row. The permanent Harvester uses the same allowance as gear and supports. Its pile never enters the shuffle.
- Both draws may use the same deck. A deck with one card becomes selectable when no deck can supply a full pair. If the decks run out, the player can still shop. Closing early returns drawn units in order.
- Losing a forward location preserves the one-buy fallback at base. A Fence owned at opening offers a separate discounted buy after the draw gate. A Mobile Workshop grants a market-only purchase during Produce before Pack Beasts movement.
- [Rules tests](../tests/map_market_test.gd) cover all nine draw combinations. [UI tests](../tests/map_market_view_test.gd) exercise screen controls at desktop and phone sizes.

## Support order

On your turn, open **Holdings → Reorder** during planning, order selection or shopping. Select a card, then its new slot. The other cards slide over. Each move takes effect immediately and costs nothing. New purchases join the right end. Gear stays separate.

Produce can be placed on any shared battlefield or your own base. Its location determines stack priority. Production is the same at every location. Produce grants base and field water first. Each support resolves left to right, then deployed units resolve in roster order. Conditions use the current state. An Altar that discards a Wind Farm before its slot prevents the farm from paying. If the farm already paid, its owner keeps the water. Duplicate copies have distinct slots. Pack Beasts grants a movement choice after the row finishes.

For a new ability, add an entry under `abilities` in [the catalog](../map_catalog.json). Use `PRODUCE`, `UNIT_SOLD` for the seller's support row, or `SELF_BOUGHT` for the purchase itself. The optional `requires_support` checks the owner's current supports. Effects execute in array order. See Training Yard for multiple effects and Dew Collector for a condition. The last event's successful card effects are recorded in `state.effect_log`. Base income is separate. Passive price changes and combat timing remain in their respective rule modules.

Run [the ordering test](../tests/map_abilities_test.gd) when changing timing, removal or stacking.

## Run the Map tests

From the Godot project directory, with Godot 4 on PATH, run in PowerShell.

```powershell
godot --headless --import
foreach ($test in Get-ChildItem tests/map_*_test.gd) {
    godot --headless --fixed-fps 60 --script "res://tests/$($test.Name)"
    if ($LASTEXITCODE -ne 0) { throw $test.Name }
}
```

Start with [order placement](../tests/map_order_placement_test.gd) for small examples. [Match tests](../tests/map_match_test.gd) cover cross-system behavior. [Screen tests](../tests/map_visual_layout_test.gd) exercise the hit test and drop handler in a headless scene. For manual verification, drag a physical pointer over a highlighted field and release on desktop, then repeat with touch on a phone.
