# Raid prototype

Raid is an opt-in, unrated mode in Pass and Play and Play the AI. It tests whether Oasis can support early economic investment, a credible counterattack, and a full five-on-five battle using the same rules at the table.

The default opening is shared with Standard. Each player has 3 Water, 4 buys, and an empty Caravan. During the opening deal, put units costing more than 2 Water on the bottom of the unit supply and draw replacements.

## Round sequence

1. Shop together using the usual alternating turns. Choose Attack or Defense for every unit purchase. Additional copies in the same deck upgrade that unit. A copy assigned to the other deck starts a separate unit there. Each player can move one existing unit stack between decks per Shop. A transfer ends your turn and uses zero Water and zero buys. If the other player has already passed, play returns to you. Same-name stacks merge if the total fits the unit’s maximum level. Either Caravan’s Attack and Defense piles can be opened in the Shop to see the public rosters. A separate shared Deck holds gear and Drifters. Attack and Defense each hold five unique units, for up to ten total.
2. Pass the device to set the first fight's lineups in secret. One player's Attack faces the other player's Defense. Only the two active lineups use the table.
3. Resolve that fight and set aside its points. Reverse roles. Secretly order the other two lineups and resolve the counterattack. Alternate who attacks first each round.
4. Add both raids’ points at the end of the round. A successful attack earns one point for each surviving attacker, including units still in the deck. A defensive hold or tied battle earns zero. A player wins with at least eight points and a lead. If the scores tie at eight or higher, play more full rounds until one player leads.

Gear and the Drifter, Might, Shield, and Training supply are shared. Each piece or token used in the first fight is unavailable in the second. Unused gear and tokens stay available. Purchased gear returns for the next round. Direct Caravan combat effects apply on one front: Ballistae Wagon on Attack, and Training Yard, Ration Line and Infirmary Tent on Defense.

Selling uses the usual Shop rules. When selling a unit copy, choose which deck it leaves. Selling costs no buy and
does not end the turn. The base sale price is one Water, with The Bazaar's usual bonus.

## What to test

- Does a cheap defense blunt the first hit enough to justify buying a Harvester and counterattacking?
- Can a late attack break a full garrison without routinely sending most of its army through?
- Can two sequential fights fit at the table? Test a 5v5 followed by a 2v2 over consecutive rounds.

Cathedral, Pack Beasts, and miracles sit out this prototype.


## AI playtest opponent

The unrated Raid opponent searches purchases, transfers, sales, and saving Water for a later Shop. It weighs each
move by the chance of winning the game. It tries promising moves through up to three rounds, using plausible market
draws. At Mobilize it tests different orders and supply allocations across both fights. After the first fight it
plans again with the actual result and remaining gear and tokens. Difficulty controls how much search it does.

## Card stats
Balance & stats has a **Mode: Standard / Raid** switch. Raid stat games (Run 200 / 1,000) play whole Raids with the
default setup and the training search budget on both seats, using the Play tab's Raid rules (opening Shop,
transfers, scoring). Raid keeps its own card stats, apart from Standard, and they never train the AI. Extra Raid
columns per unit: share of raids on Attack, Attack wins and Defense holds (compared with all raids).

Clear existing Raid stats before collecting balance data from the new search. The stat simulator still stops at
40 rounds. The audit reports those games separately because the leading side may still be below eight.

To keep individual games in Standard or Raid, check **Record games** before starting the stat run. Download the
resulting JSON Lines text file before closing the page. The latest recorded batch for each mode is available until
the page closes or another recording for that mode replaces it. If you stop a run, its finished games are available.
