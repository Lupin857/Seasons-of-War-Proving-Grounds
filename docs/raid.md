# Raid prototype

Raid is an opt-in, unrated mode in Pass and Play and Play the AI. It tests whether Oasis can support early economic investment, a credible counterattack, and a full five-on-five battle using the same rules at the table.

The default opening is shared with Standard. Each player has 3 Water, 3 buys, and an empty Caravan. During the opening deal, put units costing more than 2 Water on the bottom of the unit supply and draw replacements.

## Round sequence

1. Shop together using the usual alternating turns. Choose Attack or Defense for every unit purchase. Additional copies in the same deck upgrade that unit. A copy assigned to the other deck starts a separate unit there. Each player can move one existing unit stack between decks per Shop during their turn. Same-name stacks merge if the total fits the unit’s maximum level. Either Caravan’s Attack and Defense piles can be opened in the Shop to see the public rosters. A separate shared Deck holds gear and Drifters. Attack and Defense each hold five unique units, for up to ten total.
2. Pass the device to set the first fight's lineups in secret. One player's Attack faces the other player's Defense. Only the two active lineups use the table.
3. Resolve that fight and set aside its points. Reverse roles. Secretly order the other two lineups and resolve the counterattack. Alternate who attacks first each round.
4. Add both raids’ points at the end of the round. A successful attack earns one point for each surviving attacker, including units still in the deck. A defensive hold or tied battle earns zero. A player wins with at least eight points and a lead. If the scores tie at eight or higher, play more full rounds until one player leads.

Gear and the Drifter, Might, Shield, and Training supply are shared. Each piece or token used in the first fight is unavailable in the second. Unused gear and tokens stay available. Purchased gear returns for the next round. Direct Caravan combat effects apply on one front: Ballistae Wagon on Attack, and Training Yard, Ration Line and Infirmary Tent on Defense.

## What to test

- Does a cheap defense blunt the first hit enough to justify buying a Harvester and counterattacking?
- Can a late attack break a full garrison without routinely sending most of its army through?
- Can two sequential fights fit at the table? Test a 5v5 followed by a 2v2 over consecutive rounds.

The late-offense test uses a public Siege Workshop. Spend two Water to build it, then two Water in a later Shop to finish it. Each step uses a buy and ends the shop turn. The finished Workshop gives the attacking Vanguard +1 damage and Shieldbreak on its first normal attack. Cathedral, Pack Beasts, and miracles sit out this prototype.


## AI playtest opponent

Raid uses the standard AI’s card valuation, token placement and gear heuristics. It values buys against the public Attack and Defense rosters and estimates the economy horizon from the distance to eight points. It tests lineups against guesses drawn from public information, evaluates expected points, and may save supplies for the counterattack. This opponent is unrated.
