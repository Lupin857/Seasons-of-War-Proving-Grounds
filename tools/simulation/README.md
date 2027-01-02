# Run an Oasis study from a phone

Use GitHub in Safari or Chrome. Sign in with write access and choose a study.

- [Balance Study](https://github.com/Lupin857/Seasons-of-War-Proving-Grounds/actions/workflows/oasis-balance.yml) runs Hard against itself. Each game has a different deal.
- [AI Benchmark](https://github.com/Lupin857/Seasons-of-War-Proving-Grounds/actions/workflows/oasis-ai.yml) compares Hard to the existing Tree policy or Hard at twice or four times its search budget. Each deal is played twice with the policies swapped. 1,000 games means 500 deals.
- [Rules Experiment](https://github.com/Lupin857/Seasons-of-War-Proving-Grounds/actions/workflows/oasis-rules.yml) compares Hard self-play under the original and modified settings with the same deals. 1,000 per version means 2,000 games. Choose opening_water (0–12, originally 2), target (5–20 VP, originally 10), or price (1–9 Water and the exact title of a unit, Support or Gear). Price changes the shop quote alone, preserving deck tier, resale and discounts. The default experiment starts each seat at 3 Water. No rule is saved to the game.

Tap **Run workflow**, leave the branch on main, select a count, then confirm. Start with 16 games for a smoke test. Seed 0 derives a fresh starting seed from the run ID. To reproduce a study use the printed seed and same revision. The run summary shows the native policy identifier. This release uses the checked-in Next engine. The Windows-only Shop v5 and adaptive prototype are unavailable until integrated and verified.

Open the completed run to read the Summary. Download the oasis artifact within seven days for summary.md, games.csv, cards.csv, plan.json and eight gzip JSONL parts. Each part ends with the shard plan and timing. The per-shard intermediate artifacts expire after one day. Results and inputs are public. Use synthetic data only.

## Interpretation

Card take rate counts a seat once per game with a legal opportunity. Raw impact is the percentage-point difference in match win rates between buying and skipping among those seats. Purchases are self-selected. A positive value can reflect already being ahead. Blank means one group is empty. In AI Benchmark cards are grouped by policy. In Rules Experiment they are grouped by version. In games.csv arm 0 or 1 indicates the challenger seat for AI and baseline or variant for rules. Seats are zero-based.

The AI test uses independent deals as observations and exact two-sided sign probabilities on decisive pairs. The paired intervals are large-sample approximations. The rules comparison measures within-deal changes in outcomes, not a head-to-head victory between different rules. Pick one main metric before looking at results. Check surprisingly large changes on fresh deals.

## Maintenance

Manual jobs use standard Ubuntu runners, no game client, read-only repository access and no external AI inference. Each shard compiles in a disposable copy using the existing native balance recorder. When changing the roster, review the combat catalog transfer against godot/map/catalog.gd and godot/tests/map_native_combat_test.gd. The native roster digest rejects unexpected names. Recheck the adapter when changing the Session API or build profile. Keep v5 runs distinct from older Next results.
