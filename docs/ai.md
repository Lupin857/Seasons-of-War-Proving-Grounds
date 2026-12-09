# AI

AI code lives in `js/engine/07-ai.js` and `js/engine/08-search.js`, and runs in Web Workers and `tools/golden.mjs`.
Training and ratings live in `js/engine/09-learning.js`. Any AI change needs the golden test (`check` for refactors, `record` + a note in the
commit for intended behavior changes).

## Principles (Brian's, don't break without asking)
- **Every real decision is judged by one number: the chance of winning the whole game afterward.** Buying a Moisture
  Harvester, saving money or buying a unit that helps now are all compared on that scale. No flat scores or crude
  constants for final choices (e.g. a Might token's worth depends on power breakpoints).
- **Difficulty = thinking budget** (search depth, playouts, test battles), like limiting a chess engine. Weaker AIs make
  misjudged close calls and short-sighted choices, never deliberately thrown ones. **One exception: the Novice rung**
  (below) plays like a new player on purpose (Brian's call, Nov 2026).
- **Fair information:** the AI sees only what is public (purchases, Caravans, money, the order you used last battle),
  never your current deck order.
- Training AIs should be thinking AIs, not quick ones.

## Thinking budgets (`DEPTH`)
Each level sets search evals/time, depth, playouts (`po`), order guesses and shop lookahead.
- `play` (against you) and `master` (deepest); `train` (lighter, for self-play) and `t2` (between them); `fast`.
- Ladder-only weak levels: `s1`, `s2` (short-sighted: this battle only, no playouts, estimates slightly blurred),
  `g1` (one playout).

## Rated ladder (`RUNGS`)
Random buyer (anchors ratings at 400, not offered as an opponent) → Novice → Short-sighted, hasty → Short-sighted →
Glimpses ahead → Quick → Thinks → Thinks harder → Thinks deeply → Thinks deepest. A rating between two rungs plays with a
blended budget (`blendDepth`); between Novice and the next rung, each decision is one or the other. Ratings live in
`calibration/ladder`; your own rating stays in your browser. The Elo slider in setup picks the strength. Players
without a rating start at the bottom of the ladder (Novice), the default opponent.

### Novice (`NOVICE`, `noviceShop`, `noviceMobilize` in `08-search.js`)
The lowest offered rung, meant for new players. Every number is in the `NOVICE` table.
- **Shop**, rolled per decision: *shallow* 65% (the `s1` search, but never sells or freezes, economy cards lose
  `NOVICE.econ` win chance, and it buys its best card instead of passing if that's within `passSlack`); *lazy* 25%
  (compares only 2-3 cards it notices, by the quick `aiValue` score, economy halved); *gut* 10% (weighted pick by
  `noviceAppeal`: power, abilities, price). Lazy and gut decisions consider discard-pile cards only 20% of the time
  and use no miracles.
- **Mobilize**: 30% `s1` search; 45% strongest first; 25% the order it bought them. Outside the search it skips
  `tuneGear` and plays battle miracles early.
- **Personality** (`novicePersona`): greed, flash and laziness rolled once per game (at game start in
  02-match-recorder-ai-worker.js, so worker moves share it).
- Until a calibration includes it, `ladder()` puts Novice 150 points under the weakest rung (provisional). Test games
  (Nov 2026, 80 each): about 30% vs Short-sighted, hasty, about 91% vs the random buyer.
- Card win % is unaffected: only AI-vs-AI training games feed card stats, never games against people.

## How a decision is made
1. **Shortlist:** `aiValue(g, i, name, kind)` scores candidates from the genome weights, card opinions (`bias`), the
   combo table and `ABIL` (per-card ability values). It only narrows the options and drives imagined players in
   playouts; it isn't the final judge.
2. **Guess the opponent's order:** a few likely orders found by test battles, sharpened by the **opponent model**,
   which learns how this opponent orders their army.
3. **Search** (`SEARCH`): each option → chance of winning the game. This battle's edge is converted to log-odds and
   combined with later battles (faded edge + money gap), ignoring strength that won't last (Mercenaries, bought
   Drifters). `rob` weighs the average case against the worst case over their orders.
4. **Playouts:** play the rest of the game out many times and count wins.
5. **Mobilize:** test the candidate orders against the guessed enemy orders (`perms`, mixed mobilize).
6. Gear placement: War Drums right behind a unit with a Charge ability; War Horn right in front of one with Reveal.

**Open question (undecided):** `ABIL`, `GEAR_VAL` and `GEAR_RANK` are hand-set constants. They don't make final
choices, but they decide which options reach the search, so a badly set value can hide a good card from even the
strongest AI. Don't add more constants like these; ask Brian before removing or replacing the existing ones.

## Combo table
`syn['A>B']`: how much better a deck does with A directly in front of B than A and B separately (measured against a
Strong Villager [Pipewalker] reference on the same random battles for every pair).

## Training (Train the AI tab, designer only)
- **Evolution strategies:** the genome (`baseGenome()`, ranges in `GKEYS`) is tuned as one vector. Each direction is
  tested + vs − on the same seeds, played twice with seats swapped so luck cancels. Momentum, capped steps.
- Only `rob`, `read` and `omk` take part in real decisions now; the rest shape imagined players in playouts.
- **SPRT safety check** (as Stockfish's Fishtest): keep or revert a step. **Hall of fame:** flags a clear loss to past
  champions (~43%).
- **Card opinions:** from card stats, each often-bought card's buyers are compared with players in the same position
  (behind/tied/ahead), measured against the average purchase; capped nudges; opinions fade toward 0 so dropped
  cards get retried. Plus **learned pairings** and **situational opinions**.
- Self-play runs in a worker pool (`aiWorkerMain`, `workerMain`).

## Where the AI is stored
- Artifact database: `ai/brain` (meta) + `aibrain/c0..` chunks (per-level variants `ai/brain-t<L>`, `aibrain/t<L>c<k>`),
  pushed by `pushBrain` ("One AI everywhere").
- The website plays from the `#snapshot` JSON. After training or AI changes, refresh it (CLAUDE.md, "Refresh the
  snapshot").

## Raid playtests

The [Raid prototype](raid.md) reuses Standard's Shop search, lineup permutations, and guesses about the other
player's order. Raid compares legal purchases and deck assignments, transfers, sales, purchases after a sale, and
saving Water by estimated game win probability. The Shop first estimates both fights for each option. It then
samples plausible draws and plays promising options through the current round and up to two more. At the cutoff,
the score and expected raid points estimate the rest of the race to eight. Saved Water and income matter through
the purchases they make possible in the simulated Shops.

On larger budgets, shortlisted Shop moves start with the same two sampled futures. Close choices, passing, and
the strongest economy purchase get the remaining samples. Each simulated state keeps its completed samples for
reuse. Imagined players also reuse a card's base valuation when comparing its Attack and Defense assignments.

The first Mobilize decision tries different orders and ways to spend supplies, then checks the counterattack with
what remains. The second decision uses the actual first fight's result and remaining supplies. The AI can see public
rosters, earlier revealed orders, and its own Black Market peek. It samples unseen market cards and guesses the
other player's current order. The live Shop and Mobilize searches run in the background when workers are available.
In each fight, candidate lineups start against the same two opponent guesses, when available. Close orders and
supply allocations get the remaining guesses. First-fight results with the same points and supplies reuse the
same counterattack evaluation.

Raid is unrated. Beginner through Master change its thinking budget. Raid stat games use the training budget.
`node tools/raid-audit.mjs` compares this budget with the old AI, forced buys, a defense-first economy opening, and
full-game playouts on paired seeds. Its output includes confidence intervals, game length, and the 40-round guard count.
Use `--scenario adaptive` to compare adaptive Shop and Mobilize sampling with fixed sample counts on the same seeds.

## Map vs. Rival (Godot)

Map mode exists only in the Godot project, so its rival is GDScript: `godot/map_rival.gd` (strength levels),
`godot/map_search.gd` (one decision), `godot/map_moves.gd` (legal moves, lineups, hidden-information sampling),
`godot/map_ai.gd` (the imagined player) and `godot/map_eval.gd` + `map_eval.json` (win-chance estimate). The game
screen, the headless simulator and the tests all call the same code with the same seeds, so a simulated rival plays
exactly like the one on screen.

- **One number:** each legal move (or lineup) is judged by the chance of winning the match afterward. For each
  sample the rival resamples what it can't see (your face-down orders and hand, from the public record of revealed
  orders; the shuffled supply decks; your lineup), applies every option to the same imagined position, plays on with
  the imagined player for both seats and scores where it stops. Clear losers are dropped at a quarter and half of
  the samples.
- **Imagined player** (`map_ai.gd`): in its default smart mode it buys the card and makes the march that most raise
  the estimate (battles fought out quickly with plain lineups); plain mode is the original fixed-score player, kept
  only as a baseline. It never makes the rival's real choices.
- **Estimate:** a logistic model of score need, race to the target, army strength, expected water, shop tier and
  tokens, fitted by `tools/map_fit_eval.gd` from simulated games. Mid-round, held battlefields count as points
  about to score (as the rules award them at round end, center bonus included). Refit after rule or AI changes.
  **Not yet refit for the Dec 2026 rules** (no income, Produce for 2, opening draft, Support row, center bonus):
  the features follow the new rules (expected water is two Produce orders a round; hand Drifters count as army
  strength) but the weights are still the ones fitted under the old rules.
- **New choices (Dec 2026):** the opening draft, readying defeated units with a Mobilize on your base, Scrap
  Dealer's gear and Pipewalker steps are ordinary moves in `map_moves.gd`, so the search judges them like any other.
  The imagined player drafts and buys the Dealer's gear when that raises the estimate, readies as many as fit, and
  places a Mobilize on its base when two or more units wait to recover. Lineups add every hand Drifter at the back
  and give Master Swordsman up to two spare gear (`Moves.lineup_entry`).
- **Strength = thinking budget** (`LEVELS`): Novice, Hasty, Steady, Careful, Thorough, Meticulous differ in samples
  per option and guesses at your lineup. Every level currently plays out to the end of the current round: in
  Dec 2026 tests, looking a round further was too noisy to help at affordable budgets (2–30 at equal budget). Open
  work: blend round-end and deeper results by sample count (like `PO_PRIOR` in the Standard search) and set each
  level's horizon from simulations. Map levels are not rated yet.
- **Budgets count playouts, never time.** On screen the search runs a few milliseconds per frame (the web build has
  no threads); the simulator runs it straight through. Same work, same choice.
- **Bulk games:** `godot --headless --script tools/map_sim.gd -- --a careful --b hasty --games 100 --seed 1 --out
  res.jsonl` (`heuristic`, `imagined` and custom budgets like `h1s12g3` also work; `--features rows.jsonl` writes
  training rows for the estimate).
- **Tests:** `tests/map_cards_test.gd` (Dec 2026 rules and card effects), `tests/map_rival_test.gd` (copies, quick vs full battles, hidden info, determinism, screen = simulator),
  `tests/map_rival_screen_test.gd` (a full match through the map screen) and `tests/map_golden_test.gd` (re-record
  with `-- record` after an intended change and say so in the commit).
