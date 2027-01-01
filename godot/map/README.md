# Oasis Map architecture

## Combat benchmark and balance boundary

Map rules and BattleEffects in GDScript own live and simulated outcomes. AI owns search and viewer-safe sampling. Keep card effects, costs, legality and victory conditions in the rules. Test a changed rule with the same AI and deals. Check both which actions reached search and which actions won. See [the AI report](../../docs/Oasis-AI-Pilot.md) for remaining sampling biases.

Run map_ai_market_denial_test.gd with --controls for the mirrored denial, refill and exhausted-buyer controls. Omit the flag to print the tree's complete Shop menus and trial counts. Run map_ai_market_reply_test.gd to inspect 24 groups of 16 projected continuations across both seats. Its optional --strict flag requires every projection to find the known winning response where one exists. This is a research target the current tree misses. The fixture depends on Tree's internal rollout setup and must follow any changes to start or step. The constrained reply pilot remains outside the game. Retire it unless it improves decisions on ordinary nonempty markets at comparable cost.

The opt-in tree uses Search.choices and Search.apply for planning and Shop, including projected turns on both sides. Its early finish option mirrors the bell before drawing. The incumbent keeps its old menu and policy as an experimental control. Remove that exception at the decision to retire or adopt the candidate. Search retains all offered Shop commands. Once the tree delegates to a simulation, ai_tree.gd projects a complete visit for the current shopper and returns when the phase or actor changes. The acting seat's stream samples a purchase count, visible targets and possible funding. The alternative unrestricted sampler runs on one visit in eight to explore early exits or immediate resale. These are sampling assumptions, not calibrated player behavior.

The planned projection marks inventory at entry, before the first simulated purchase. A root partway through a real visit can only distinguish cards acquired since that root. When funding a chosen purchase it asks real Rules forks about proceeds including triggers. It uses the shorter sufficient prefix among up to two sampled sequences. It does not optimize every possible sale order. No shopping plan survives into the next visit or actor.

Shop command builders in ai_search.gd preserve legal order for both players. Roots, unrestricted exploration, deployments and Fence choices use the full menu. A planned continuation can ask for only draws, funding sales or replacements for the selected slot, and skip menu construction when it has already decided to finish. Price reuse ends at each command. Check both players against archived map_ai_tree_openings_test --cost-only ledgers before changing these builders. Use map_ai_shop_visit_test to distinguish a sale followed by the buyer's own choices from an immediate handoff to a sampled policy.

When every root action at a decision has zero sampled wins, the candidate can spend one additional block capped at 4x total. For each decision sum samples across actions. That equals tree_budget from the first action plus tree_reserve summed across actions. An extended 1x search can use exactly the same samples as 2x. Count that work and never combine the two as independent evidence.

Run map_ai_tree_guard_test for menu coverage, dispatch parity, projected visits, funding, privacy and sliced replay. Run map_ai_sale_test both with default arguments and with -UserArgs @('--tree') for funding decisions. Add --counterpick to test public defenses. Run map_ai_saving_test with --tree and --budget=1, --budget=2 or --budget=4 to test saving through Produce and buying at the next Shop. The test removes cheap alternatives through a synthetic known discard. Use map_ai_tree_openings_test for development only. It evaluates one chosen move followed by a common policy on 16 continuations per position. Compare times and choices separately. Reuse of deals and overlapping decisions preclude a full-game strength inference.

The AI and rules team owns two offline measurements under native/combat. The standalone program replays already formed armies. The bridge measures the cost of running those fights from an actual AI search. It is never loaded by the game or balance runner. The generated catalog reflects the current numeric definitions, but ability code is duplicated for this comparison. Regenerate and rerun on every rules or catalog change. Roster changes require an explicit effect audit. Keep one production resolver. Retire the experiment if there is no end-to-end gain, or replace the duplicate effects with a shared owner before promotion, including playback and search-trace tests.

Run `.\tools\test-native-combat.ps1` from the repository root with Godot 4.6.2 and Zig 0.15.2 on Windows. Use `-Zig` for an explicit executable, otherwise the script checks the private portable compiler and PATH. Defaults are `-Seed 813697 -Count 10000 -Repeats 5` plus 160 fixed cases. Private run folders under .playtest/native-combat contain the cases, generated catalog, executable, timed samples, hashes and differences. The standard command generates synthetic cases. The separate search replay in the report was a local diagnostic capture.

Run `.\tools\test-native-bridge.ps1` to compare the same 12 challenger decisions with Godot combat and with native projected combat. Add `-Hard` for 12 incumbent decisions and `-Match` for a fixed 10 VP development game of challenger self-play with each resolver. Use official Godot 4.6.2 Windows x64 and Zig 0.15.2. The runner takes the shared serial test lock, snapshots the scripts and data, generates ABI and catalog inputs, and builds an isolated extension. Only the staged copy changes the projected battle call. The live project is untouched. Always use a new run after editing rules or the search.

The first test exercises the ABI and invalid inputs. The next compares all combat result fields, including losses that affect Altar rewards. The frame test compares the resulting board against the recorded path. The shadow opening set runs both resolvers on the same fights. Only the separate control and native-only trials count toward speed. The checker requires matching actions, branch digests and search counts. See `result.json` and `manifest.json` in the new .playtest/native-bridge run folder. A missing result, drift or disagreement invalidates the comparison. Run `node --test tools/native-bridge/verify.test.cjs tools/ai-speed.test.cjs` for checker tests.

This is a single-worker diagnostic. Keep the static bridge counters out of threaded workloads. The generated card values protect against stale numeric data only within the staged comparison. Treat all ability changes as requiring independent review and fresh comparison, even if these tests pass. Do not use the bridge for balance studies. It can be retired once one authoritative rules implementation provides both projected and recorded fights with verified replay, decision and end-to-end performance.

## Match wear

MapScreen owns WearHistory, a cosmetic reader of resolved battle frames. Use a unique battle key once per committed battle. The battle view samples the versions for its playback step. Neither playback nor the simulator advances the live rules RNG. Physical cards use map IDs, battlefields use -100 minus the board location. Formation carries local gear wear with each sheet. Hidden stock must clear wear and use the uniform reverse. Only a viewer-authorized face may copy the marks.

WearFinish binds compact marks to stock instances and TileStock owns the corner mesh. WearSettings groups production sliders in the Lighting tab under Cards and wear. Keep the simulator and print library diagnostic only. For regression use wear_history_test, map_wear_finish_test, wear_progress_test and map_wear_samples_test. Inspect an unchanged seed at all four checkpoints before adjusting the provisional rates.

## Tabletop scale

Use `Layout.WORLD_CARD` in [layout.gd](../map_lab/layout.gd) for physical dimensions. A battlefield spans two card widths. Use the projected footprint for screen spacing only. Measure mesh axes in world coordinates when comparing seats, since perspective naturally changes pixel dimensions. Rotate defeated cards without exchanging their dimensions.

Local hands, the opening draft, formation and Mirage may enlarge cards for reading. F6 Battle attachment timing controls are production settings for lifting, inserting, canceling and returning to the bench. FormationView reuses the clearance animation and changes only the duration for each outcome. Attachments inherit their owner's transform and use a constant step per sheet. The hand facing slider rotates each local row around a shared plane. Hand motion measures layer separation along that plane’s normal. The inspector brings stock closer to the camera. Combat frames the table with the camera and restores the previous view on return. Run [visual layout](../tests/map_visual_layout_test.gd), [attachments](../tests/map_attachment_test.gd) and [battle camera](../tests/map_battle_camera_test.gd) after changing these paths.

## Match flow

Seat 0 opens the first planning round. After scoring, the player with fewer victory points chooses who starts next round. On equal scores, the other player starts relative to the previous round's actual starter. A finished match skips this decision. The starter places the first order and has first priority to resolve an exposed order. A blocked stack can still pass priority.

The score screen queries `first_chooser()` and `automatic_starter()`. On a tie, call `next_round(keep)`. Otherwise pass `next_round(keep, chooser, starter)` with both seat indices. Recovery and initiative commit together, so canceling a recovery choice leaves the round unchanged. See `map_initiative_test.gd` and `map_initiative_ui_test.gd`.

For AI initiative, `map_ai.gd` evaluates both starters through the existing search. The chooser supplies the viewpoint even if someone else resolved the final order. Each branch starts with the same sampled roster, supply and recovery choices. The first search round is the upcoming round. Live play slices this work across frames. Headless matches use the same decision synchronously. Projected future initiative uses a paired sample for each seat. Live starter choices compare simulated match results. See `map_ai_orders_test.gd` for paired sampling and hidden information checks.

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

The experimental tree caches grouped legal planning commands for one decision. The layout stays fixed during that decision. The acting seat and its remaining order counts determine the legal menu. Every visit draws the order and destination again. Invalidate this optimization if placement legality or ordering starts depending on stacks, control, or other changing information. Run `map_ai_routes_test` for both seats and two field layouts and `map_ai_tree_guard_test` for hidden twins and sliced replays.

BattleRules owns `capture_frames` and defaults to recording. Projections disable it to skip text, event construction and snapshots while retaining the same hit and ability code. Keep combat decisions independent of captions and notes. Use `map_ai_movie_test` to compare projected and recorded results, then compare the case count, frame count and both digests with the original run for the same catalog and engine. A deliberate rules change requires a fresh baseline.

For timing changes, pass two distinct unedited logs to `node tools/ai-speed.cjs --openings before.log after.log` or `--match` for full development games. Use `map_ai_tree_openings_test --tree --cost-only` with and without `--fresh`, followed by `map_ai_match_cost_test --seat0=tree --seat1=tree` and `--seat0=tree --seat1=hard`. A different trace, workload or decision is a failed timing comparison. Keep all development seeds out of validation.

New matches deal three different battlefields from the six in the Map catalog. The deal uses the match seed after the market shuffle. Prepared positions keep a fixed layout. Deployment restrictions follow Namak River in any slot. Movement along the routes stays legal.

Use the Game menu to choose Easy, Normal or Hard. Hard is the default. Easy samples one possible hidden state, Normal samples three, and Hard compares simulated wins per trial for every generated action, then tests up to four finalists against sampled replies and adaptations. Each decision uses the same possible worlds for competing options. The 18-round guard reports unresolved trials separately and awards them no win. Equal win fractions prefer more immediate match wins, then a reproducible tie break. All levels use the same rules, starting resources and private information boundaries.

### Investment and defense diagnostic

Run `./tools/test-map.ps1 -FixedStep -Script res://tests/map_ai_investment_test.gd` from the repository root. No arguments tests the frozen Hard player. Add `-UserArgs @('--controls')` for the 24 prescribed lines, or `-UserArgs @('--tree','--budget=1','--strict')` for the offline challenger. Repeat at 2 and 4. Omit --strict for exploration. A passing diagnostic run without --strict can include choices made on zero wins.

At 9-9 the actor can use Wind Farm to fund a later purchase or buy defensive gear immediately. Both cases use identical current offers and a deliberately depleted supply. The opposing player commits to invading if able. Control, reserves and equipment change together. This tests a tactical response and its follow-through, without estimating card strength or the value of any single difference.

Each INVEST bot row lists the opening alternatives as [choice, wins, trials, unresolved, max depth, reserve trials]. The evidence array records non-forced choices and aggregate unfinished and invalid counts across each menu. Strict mode requires winning 11-10 while holding the center and finding a simulated win for every chosen alternative with no invalid or unresolved searches. The test repeats the opening with a different hidden deck order and live RNG state. It never requires the player to follow a hardcoded purchase script. A sequence of supported decisions need not reproduce one exact initial rollout.

After a root choice, the candidate uses its existing Shop simulation the first time an optional decision occurs at a new Shop observation. Observing that hand again at the same node begins individual command search. The first projection counts as a trial of its parent with no fabricated child actions. The guard test checks a single node across hidden twins. Review this policy if public-counterplay or sale tests regress, or if distinct hands rarely receive a second visit.

### Projected movement and equipment

Hard and the candidate resolve a simulated formation once through the shared Search hook. Hard keeps its former lineup. The candidate rotates the acting player's physical gear pool when gear competes for too few slots and keeps the original lineup among the options. In the one-slot, two-item case the old kit has two chances in three to remain. Both actors commit independently. At a real formation decision the candidate still compares Formation.choices by simulated outcomes.

For a projected move onto a friendly site with only lone garrisons available, the candidate samples legal groups including passing. On other nonempty moves, one in eight simulations uses the same wider menu. Groups with several ways to retain troops after overflow receive one group draw. The ordinary policy still favors advancing. These are provisional sampling choices. AI owns their removal when an actor-relative search can choose among these moves at comparable cost.

Before sampling a projected march with at least one origin and no stacked orders left, the candidate tests whether passing immediately wins for the acting player. A public upper bound on field points skips impossible wins. The shared rules execute the pass in a fork of the sampled position. Only a score phase naming that actor as the winner forces the choice. Pending shifts, ties and losses fall through to the ordinary policy. If private effects ever start awarding end-of-round points, revisit the public bound and the observation boundary before using this shortcut. The search ledger records pass_probes, pass_wins and pass_unresolved separately. No check adds a root sample.

Use test-map.ps1 in fixed-step mode with map_ai_projection_test.gd and --tree --strict to verify both seats take proven wins, still explore alternatives in unresolved positions and win the real decisions. The test counts overtime separately. Hidden twins, the rival perspective, Pack Beasts continuations and the two simulated battle paths are controls. The same flags on map_ai_denial_test.gd check covering the stack and timing the reveal at three budgets. Pass --tree to map_ai_orders_test.gd for chooser privacy, matched starter samples and legal round transition. The latter does not establish that the better starter was chosen.

For an isolated cost check use map_ai_tree_openings_test.gd with --cost-only for Hard and --cost-only --tree for the experimental player. Each run times the 12 choices, records active branches and a digest per decision, and skips the evaluation games. Dot-source the launcher in a separate PowerShell script block to read the completed child process CPU total. This includes startup and fixture work, unlike the wall time measured inside each choice. For example

```powershell
& {
    . ./tools/test-map.ps1 -FixedStep -Script 'res://tests/map_ai_tree_openings_test.gd' -UserArgs @('--cost-only','--tree') -TimeoutSeconds 550
    $child.TotalProcessorTime.TotalSeconds
}
```

Keep the log for each version before the next run replaces it. Compare inputs by seed, phase, seat and position stamp. Check Hard's actions and complete branch digests across revisions. Changes to the experimental policy can change the length of simulations. Time savings from changed work do not establish an engine speedup.

For projected battles in scoring reach with no stacked orders, the candidate can compare two fully equipped options on one real single-slot fighter. Each seat samples two worlds from its own observations. Try at most two opposing answers in each, eight extra engine combats per acting side. Only a unique option winning every modeled reply with all outcomes terminal overrides ordinary sampling. Larger menus, unresolved follow-ups, and ambiguous outcomes retain the earlier policy. A modeled win against this sample need not beat every legal defense. Never select from the other side's actual simultaneous commitment. The counters gear_probes, gear_worlds, gear_combats, gear_wins, gear_unresolved and gear_decisive measure this work separately.

The projection fixture includes a test-local gear power reversal, a known counter, and concealed attacker twins. For a second opening set use --fresh on map_ai_tree_openings_test.gd. Its second set and the original four deals are development only. Exclude both sets, derived worlds (seed × 100 + 90000000 through +15) and continuation streams (world + 12345) from any confirmatory test. Each opening result compares one move followed by a common policy. The 16 paired continuations per position share a deal. Report effects by deal and count unfinished pairs separately.

### Map shadow ownership

The table sun in `tent_lighting.gd` owns directional shadows from physical pieces, including lifted cards, coins, wound cubes, standards and the shop tray. F6 Lighting controls sun shadow opacity with `light_cast`. The separate `light_contact` control adjusts local grounding at feet and card edges. Keep directional silhouettes out of contact shaders. Test each channel alone and together with `map_shadow_integrity.gd` and inspect the opening deal and flip with `map_opening_test.gd`. The native-size fixture runs in a hidden window. Use a separate isolated fullscreen run for pacing.

The bell and Mirage preview render in separate viewports for compositing. Their inexpensive overlay shadows follow shared controls. Check both during lift and crossfade if the viewing angle changes. Classic battle has its own wound presentation.

### Headless balance runs

See [simulation integrity](../../docs/balance-integrity.md) for source checks and replay accounting, and [public orders](../../docs/ai-orders.md) for the AI information boundary. The raw pair lives in `pairs.jsonl`. A matching same-strength replay is excluded from the game totals.

Double-click [Balance-Oasis.cmd](../../Balance-Oasis.cmd) in the repository root. Press Enter to accept each default. For a repeatable run in PowerShell from the repository root, use

```powershell
.\tools\balance-map.ps1 -A normal -B easy -Seed 1 -Pairs 2 -Goal 8
```

The runner starts one silent Godot process per pair via test-map.ps1. Each seed plays twice with the opponents swapped and the initial deal fixed. Matching difficulty levels repeat a deterministic game. Count distinct seeds when judging evidence. Start with a small run before choosing a large batch. Leave other automated tests closed while running.

Each timestamped directory under `.playtest/balance/` contains summary.txt, games.csv, fields.csv, matches.jsonl and sources.txt. The field table separates left, middle and right and records rounds, unclaimed rounds, battles and points by seat. Use matches.jsonl for individual picks, purchases, orders, battles and round scores. Sources.txt records source hashes. Compare runs only after checking rules, private information and opponent quality. A strong card's observed win rate can reflect who chose it and when.

Each player starts with 2 Water. Players alternate free picks from four units drawn from the 1-cost deck. Each takes two units to Base. Each free pick triggers its usual purchase effects before play passes. Recruiter offers still cost Water, Scrap Dealer offers free gear and Pipewalker may deploy immediately. Round boundaries carry Water forward without passive income. Produce, card effects and sales still pay out. The lab uses a prepared position. Choose **Game → New Map match** to test the opening.

[Map AI](../map_ai.gd) compares actions in [sampled worlds](ai_world.gd) that hide private information. [Search](ai_search.gd) simulates the strongest candidates using the match rules and [policy](ai_policy.gd). Treat win estimates as comparative scores until calibrated. Run [draft](../tests/map_draft_test.gd) and [search](../tests/map_ai_search_test.gd) tests before comparing openings with [seat-swapped matches](../tests/map_opening_smoke.gd).

## Recruitment and the shared market

[Market](market.gd) owns the shuffled decks, public row and temporary hand. [Shop rules](shop_rules.gd) checks prices, space, replacements and payment. [Merchant view](merchant_view.gd) presents the desktop tray and hand. [Shop view](shop_view.gd) provides compact controls. Both AI and human players call the same draw and buy commands.

On desktop, the blue gems under each deck show the unit price. The tray bell ends shopping. The bowls show Water and the counts remain exact above 28 tokens. The screen displays payment and card rewards separately after a successful purchase. See [payment tests](../tests/map_payment_test.gd).

During Shop, drag an eligible Base or recovery unit or an owned support anywhere onto the brass tray. Each sale gives 1 Water without consuming a purchase. Units return to the bottom of their cost deck, supports go under the shared stock, and Moisture Harvesters return to their permanent supply. Only units trigger unit-sale effects. Dragging between slots on the rug still reorders supports. Cancelled drops leave the match unchanged. See the [unit sale tests](../tests/map_sale_test.gd) and [support sale tests](../tests/map_support_sale_test.gd). Adjust desktop motion in **F6 → Shop**.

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

## Formation and battle

On the desktop tabletop, [FormationView](formation_view.gd) edits a temporary [draft](../mobilize_draft.gd). Deck index zero is the rightmost card and charges first. The opponent's row shows backs until confirmation. The bell and Space share [confirmation](confirmation.gd). Locking the draft sends both formations to the existing resolver once.

[BattleView](battle_view.gd) replays the resolver's snapshots using the shared [battle transport](../battle_screen.gd). A replay uid tracks one fighter across steps. A map_id links it back to a roster entry, including when several units share a name. The two decks are face up throughout combat. [BattleTransition](battle_transition.gd) tracks the camera and exit poses. After Return, the rules assign survivors and casualties, then the normal Map flight code animates to those actual destinations.

Each [wound cube](../battle_wounds.gd) represents one point of damage. The [wood finish](wound_finish.gd) builds a shared, mipmapped texture of normals and height from the six wood faces. [Live drops](wound_drop.gd) choose open spawn points and run once in card coordinates. Combat can continue after contact while the bodies settle. New hits join the same simulation. [Wound sand](wound_sand.gd) uses the same local 3D erosion field for exposed wood and released grains. Visual timing never determines the damage amount.

Run [formation and battle checks](../tests/map_formation_battle_test.gd) and [confirmation checks](../tests/map_confirmation_test.gd) after changing these transitions.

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

## Water bowl finish

The production shell in water_bowl.gd uses one cached mesh, local XZ contact UVs and a second UV channel along the curved wall. Each seat has an independent material for its coin contacts. The six production multipliers in F6 Materials > Water bowls default to 1x for approved A. tabletop.gd applies them at creation and on Materials changes. Hammer marks control normal strength. Warmth, saturation and brightness affect the alloy. Reflection strength scales the reflected environment and roughness changes highlight spread. Direct light still reaches the bowl with reflections at zero. Shared lighting and the coin material remain separate.

## Card satin

The production Resting strength control under F6 Lighting > Satin cards sets the flat-card fraction of the tilt highlight. At 0.40x flat prints receive 40% of the full response. The shared stock shader blends toward full strength with tilt or pickup. Mirage stages use full strength. The original comparison at 0% tilt mix bypasses this control. Run map_satin_test.gd rendered to check left, center, right, held and preview response.

The Mirage preview moves this broad highlight with its eased tilt across portrait and landscape prints. Its screen-space shadow approximates lift from that pose and uses the shared sun direction. Keep this overlay inside its padded viewport. Revisit if previews become world geometry. The rendered map_satin_test captures left, center and right poses.

## Face-down battle cards

TileStock.BACK_OFFSET compensates for the offset between the mesh origin and the middle of the thin card. Apply it once at a physically flipped endpoint. Keep the upright pose for projected input, return art and replay layout. The rendered map_formation_battle_test checks both seats after defeat and when seeking, including pile picking.

## Contact shadows on moving pieces

The sun owns cast shadows. The stock contact shader uses the local tilted plane for gap and depth rejection. For a disappearing order or shield, bind the erosion axis and seed after setting the print parameters, then use TileStock.erode to drive both the print and its contact. The same release_front function drives the cut. Rewinding restores the original sheet and contact.

Map wound contacts evaluate the wood release field near the underside of the cube. The existing quad also approximates shadowing beneath low grains during breakup. Airborne grains have no individual shadow maps. Revisit if a close-up shows the approximation separating from the dust. Use map_formation_battle_test with --capture for a matched comparison. F6 contact, cube shadow, wind and density remain the controls.

### Battle sand and standards

Wounds, discarded tokens and retiring standards use BattleSandCloud. Each source defines release coordinates in its own material. After release the shared particle shader follows Mirage airflow in viewport units while keeping the grain at its release depth. The battle clears loose clouds on rewind and preview exit. Token gains still use the reversible formation effect. Loose GPU grains can finish while an animation preview is paused.

BattleView places the existing defender and the arriving attacker diagonally as the decks gather. StandardHandoff handles both seats and plays before BattleTransition releases the camera. Finish starts the strike, fall and return. A subsequent board click speeds up the remaining sequence. Mutual elimination drops both markers together. The battle rules remain the sole owner of the outcome. Normal map redraw restores permanent markers.

F6 → Standards → Replacement preview is a diagnostic in its own 3D viewport. Replay, seek, pause or loop either winner or a double loss with zero to eight example attachments. Geometry uses the live choreography. Loose grains continue in real time. The preview does not advance the match. Battle positions, gusts, sweep, rebound, landing and speed are production settings. Run map_standard_handoff_test for both outcomes, simultaneous loss, seek, cleanup and accelerated Finish.

BattleTokens compares visible snapshots and also handles defeated fighters. A spent token dissolves under the moving fighter, with remaining gear closing the gap partway through. The projected print mask follows the exposed cards through the grain tail. Production controls live under Attack → Battle tokens and Discarded token sand, Battle → Attachments and Wound sand. Use map_battle_tokens_test and map_attachment_overlap_test to check restoration and clearance.

BattleTransition fades the parchment, rugs and wood together while keeping card materials and the stage lights shared. Battle → Camera and lighting retains the saved vignette key for Surroundings dimming. Run map_formation_shade_test with rendering and fixed steps to compare the same faces under both light directions.

The production F6 groups are Battle for wound sand, Attack for discarded token sand and Standards for replacement timing. Sand supplies common cursor force and radius. Use map_wound_motion_capture, map_battle_tokens_test and map_standard_handoff_test with rendered fixed steps and --capture. The formation battle test compares the top of each defeated stack with its contact shadows enabled and disabled.

HandMotion reserves an extra 1% of projected card width during hover to preserve tilt clearance. Zero spread remains disabled. Use map_mirage_test at fixed step for the sweep check.

Mirage reverses an interrupted shimmer or partial reveal at the original speed. Hold pointer tilt on exit and retrace scale, angle and exposure. Fully revealed prints release sand. Test interactive interruption and immediate privacy resets with map_preview_position_test. The map_satin_test --linen diagnostic compares preview grain against zero at two satin levels.

### Hand position and table motion

Camera > Hands uses signed percentages of nominal card height. Zero keeps the original layout. Layout.hand_offset moves existing projected anchors for planning, shop, the shared draft and formation. The rival shop fan stays beside the tray. Formation limits bench travel to protect the drop area. Exercise map_hand_reach_test and map_formation_battle_test with --formation-layout.

Lighting > Card stock and wear separates close and distant linen strength from weave tightness. Ambient dust uses one persistent MultiMesh and responds to cursor and card wakes. Set amount to zero to disable. Test with map_satin_test --linen and map_ambient_dust_test.

Lighting > Card previews controls source matching, exposure and satin gain. Mirage snapshots the visible card's position and inclination at open, moving the preview camera and stock together while the lights stay in board coordinates. The stage never retains a gameplay card. Tilt still sweeps the satin highlight independently. Use map_preview_light_test for identical Shop artwork with both sun directions and gloss off and on.

AmbientDust integrates each mote's position and velocity through a changing current and two bounded trails of moving eddies. SandWind and board motion supply the swept impulses. No home position is stored. Run map_ambient_dust_test for stationary drift, lasting displacement, card response and resize.

Lighting > Cursor reflection uses shadowless OmniLight3D sources. CursorLamp reserves bits 17 and 18 for brass and card stock. TableLightEffects retains bit 19. The raised hand sits close to the camera, so it needs a separate short-range copy on the same ray. The bell's cached viewport maps the table lamp into its own coordinates. Revisit these copies if hand depth or bell rendering changes. Paper, cloth and wood receive no cursor light. Enlarged previews retain independent tilt. Run map_cursor_light_test with the probe enabled to check exit, reach, bare paper, stock and the bell.

Opening > Bowl physics selects the tabletop animation experiment. WaterBowl owns drag travel in bowl diameters, maximum tilt in degrees and the fraction held off center. Classic uses WaterPile at 120 Hz and kicks exposed coins on a fast center crossing. Rigid body coins enables a private collision world for drags of settled piles. A spring moves the collision shell and individual disks can tumble through contact. Rim assist steers high coins inward. Missed collisions have a safety catch. Opening > Rigid coin settling controls the delay, extra drag, speed threshold and time limit. Repeated slow contacts progressively damp spin and sliding. Both sleep and the time limit retain the last visible poses. The limit waits for contact on airborne pieces. Payment and delivery retain surviving orientations while WaterPile updates their supports. See map_bowl_settle_test for repeated flick and reversal coverage. The temporary world is freed on settlement or cancellation. The foot follows the mesh and the contact shadow stays on the rug.

Physics properties such as friction, damping and bounce apply at the next gesture. Each rigid click adds an upward and sideways impulse to the current bowl velocity. Click flick adjusts each impulse. Max flick force caps the combined launch speed in bowl diameters per second. Zero disables clicks. Repeated clicks preserve the collision world and original home pose. Only contact turns the coins. Opening > Bowls and Water retains overall shake strength, classic flick gain and ordinary drop controls. New drops and opening playback use the original deterministic pile so that scrubbing the opening can reproduce it. Opening cancels the drag before recording the home pose.

Counts, payment and drop completion remain independent of the gesture. Shop and draft retain their input priority. Tabletop animation owns this trial. Choose after reviewing motion in both seats and isolated frame times. Remove the rigid sandbox and its controls if cost or motion is unacceptable. If adopted, retire the classic drag kick and comparison toggle. Run map_water_rigid_test, map_water_toss_test, map_tuning_navigation_test and map_payment_test. Run map_bowl_benchmark rendered in real time twice, first without arguments and then with -UserArgs '--rigid'.

### Formation gathering

BattleView runs gathering on the battle playback clock. F6 → Battle → Deck gathering exposes production controls for compression, gathering, stagger within the gathering time, paired drop, puff amount and duration, gear extension and pause before the first charge. Only the exposed fighter spreads its attachments. The same reveal applies on promotion. Changing playback time reconstructs poses without changing the battle result. Run map_deck_entrance_test for skip, rewind, zero durations and privacy. Run map_gather_capture rendered with fixed steps and --capture for the visual sequence or in real time for fullscreen timing.

FormationView keeps tucked sheets in the fighter’s local coordinates. Only an attachment projecting into a neighboring gap can expand it. If the viewport cannot fit every sheet, keeping the outer fighters reachable takes priority. The bench keeps its own spacing. Run map_attachment_overlap_test with fixed steps for two reorders and hover, and map_formation_battle_test for F6 reset.

## Reproducing an unrestricted AI balance study

Use the existing Map balance runner from the repository root. Run these sequentially. The first command checks whether adding more sampled worlds changes choices on matched positions. The second exchanges budgets between seats. The third uses one independent seed per match after calibration.

```powershell
.\tools\test-map.ps1 -FixedStep -Script res://tests/map_ai_convergence_test.gd -TimeoutSeconds 600
.\tools\balance-map.ps1 -A hard -B hard -Goal 10 -Budget 2 -OtherBudget 4 -Pairs 3 -Seed 8301
.\tools\balance-map.ps1 -A hard -B hard -Goal 10 -Budget 2 -OtherBudget 2 -Pairs 200 -UniqueOnly -Seed 10001
```

A budget of 2 gives Hard six policy worlds per candidate and four additional response worlds per finalist. If multiple leaders are within one win of the best, they get two more shared trials at 2x. Only rates from the same stage decide between them. The game defaults to 1. The runner compares the same budgets under both seat assignments unless UniqueOnly is specified. Use UniqueOnly only with identical agents and budgets. Keep the source manifest with the output. Continue an interrupted run only from the first missing seed after verifying identical manifests. Reject repeated seeds, incomplete outcomes and invalid search actions.

The choices log records pre-action prices, Water, score and legal slots. A purchase replaces earlier passes for the same player, card and phase in that game. Inspect the SQLite card_outcomes view to distinguish a legal pass from an unaffordable offer. The raw matches and database belong in the private run folder. Use a fresh database path on each import.

```powershell
python tools/map_balance_insights.py RUN/matches.jsonl --db RUN/insights.sqlite
python tools/map_balance_patterns.py RUN/insights.sqlite
```

Impact is the percentage-point difference between win rates when taking and passing, with 20 observations required on each side. Score-adjusted edge compares each take with the baseline for players ahead, tied or behind. Pressure weights that edge by take rate. Pattern comparisons use only games where the two players differed, counting each game once. Their intervals describe sampling uncertainty and do not account for all comparisons or confounding.

Combat snapshots opposing power before simultaneous Charge effects, including repeated Challenger triggers. Before an attack, lock in Underdog gains and Dread-Mount targets before removing old Might and equipment, applying new gains and resolving locked defeats. Check both seat assignments with map_simultaneous_buffs_test.gd.

Hard uses public sightings, known purchases and legal hidden order samples. Each reply probe resamples from the acting seat and screens up to six alternatives on a shared match continuation and retests up to three on another. Reusing an identical response within a decision never adds a trial to the sample count. The subset rotates across samples. The remaining moves use a seeded policy, including approximate formation, garrison and recovery decisions. Formation and large marches generate bounded sets of options. A sampled win fraction describes those continuations, not optimal play. Easy and Normal retain positional estimates. Revisit these before treating observed pick rates as a balance target. The budget benchmark measures decision stability. It cannot certify optimal play.

Hard planning caches reachability only within a rollout and round while placing orders leaves unit locations and ownership unchanged. Invalidate routes if placement ever mutates either. When the opposing score plus available VP reaches the target, a zero-win planning screen containing immediate losses gets three extra shared worlds per budget block. Ties at zero prefer fewer immediate defeats at the same search stage. A visible stack hash breaks remaining ties. Probe searches do not recurse into this extension.

Run tools/test-map.ps1 with -Script res://tests/map_ai_comeback_test.gd for the 0-7 survival check. Use -FixedStep -Script res://tests/map_ai_convergence_test.gd -TimeoutSeconds 2400 for matched budgets. After the denial and counterpick tests, node tools/studio/exam.cjs validates and publishes the 18 decision examples. See docs/Oasis-AI-Pilot.md for the frozen paired study and post-study changes.

For speed regression run tools/test-map.ps1 -FixedStep -Script res://tests/map_ai_speed_test.gd -TimeoutSeconds 3600 on both snapshots, saving each log separately. Compare with node tools/ai-speed.cjs BEFORE_LOG AFTER_LOG. Fixture 538733 is reserved for timing. Each bot uses the shared match runner and records decision time separately from report hashing. Optional --swap reverses bots. Keep capture_frames enabled for real battles. AI projections opt out of recording snapshots only. Check map_ai_frame_parity_test and map_ai_tree_guard_test before benchmarking. The opt-in use_tree flag selects single-observer UCT with progressive widening on own actions and seeded rival policy. Revisit after independent paired strength validation, remove if inferior. AI owns this experiment.
