extends SceneTree
# Map vs. Rival rules from Dec 2026 and the Tiered Shops card effects:
#   godot --headless --script tests/map_cards_test.gd
# Start ($2, snake draft of four Tier 1 cards, no income), Produce for 2, the
# Support row, readying at base, the center bonus, and battle abilities.

const Rules = preload("res://map_rules.gd")
const Moves = preload("res://map_moves.gd")
const Battle = preload("res://battle_rules.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", label)

func _initialize() -> void:
	_start_and_draft()
	_economy_and_support_row()
	_ready_at_base_and_center()
	_produce_cards()
	_battle_abilities()
	_formation_draft()
	print("Map card checks: %d failure(s)" % failures)
	quit(1 if failures else 0)

func _drafted(seed_value := 5):
	var rules = Rules.new(10, seed_value)
	while rules.phase == "draft": rules.draft_unit(0)
	return rules

func _start_and_draft() -> void:
	var rules = Rules.new(10, 11)
	check(rules.phase == "draft" and rules.draft.size() == 4, "the match opens with a draft of four cards")
	check(rules.players.all(func(p): return p.water == 2 and p.units.is_empty() and p.support.is_empty()), "each player starts with 2 water and nothing else")
	check(rules.draft.all(func(n): return rules.cards[n].tier == 1 and rules.cards[n].kind == "unit"), "draft cards come from the Tier 1 deck")
	var pickers := []
	while rules.phase == "draft":
		pickers.append(rules.active)
		rules.draft_unit(0)
	var a: int = rules.first
	check(pickers == [a, 1 - a, 1 - a, a], "draft picks run in snake order")
	check(rules.players.all(func(p): return p.units.size() == 2 and p.units.all(func(u): return u.at >= 3)), "each player drafts two units to base")
	check(rules.phase == "planning" and rules.round_number == 1, "round 1 planning follows the draft")

func _economy_and_support_row() -> void:
	var rules = _drafted()
	check(rules.support_row.size() == 4, "four support cards lie face up")
	var before: int = rules.players[0].water
	rules._produce(0)
	check(rules.players[0].water == before + 2, "Produce gives 2 water")
	rules.players[0].support.append("Moisture Harvester")
	before = rules.players[0].water
	rules._produce(0)
	check(rules.players[0].water == before + 3, "a Moisture Harvester adds 1 to Produce")
	# Shop: the row is offered with the drawn unit cards.
	rules.phase = "shop"
	rules.active = 0
	rules.order = {"seat": 0, "action": "Shop", "at": rules.BASES[0]}
	rules.buys = 2
	rules.players[0].water = 20
	check(not rules.shop_access(rules.SUPPORT_DECK), "the Support deck is not drawn as a Shop deck")
	rules.choose_shop_tier(1)
	var offers: Array = rules.shop_offers()
	check(offers.slice(rules.offers.size(), rules.offers.size() + 4) == rules.support_row and offers.back() == rules.HARVESTER, "Shop offers units, the Support row, then the Harvester")
	var first_row: String = rules.support_row[0]
	var next_card: String = rules.supplies[rules.SUPPORT_DECK - 1][0]
	check(rules.buy(rules.offers.size(), -1), "a Support row card can be bought")
	check(rules.support_row[0] == next_card and rules.support_row.size() == 4, "a bought row card is replaced at once")
	var owned: Array = rules.players[0].support + rules.players[0].gear
	check(owned.has(first_row), "the bought card is owned")
	rules.finish_order()
	var row: Array = rules.support_row.duplicate()
	var deck_size: int = rules.supplies[rules.SUPPORT_DECK - 1].size()
	rules._rotate_support_row()
	check(rules.supplies[rules.SUPPORT_DECK - 1].slice(deck_size - 4) == row, "unbought row cards go under the Support deck at round end")
	# No income at the start of a round.
	var waters: Array = rules.players.map(func(p): return p.water)
	rules._begin_round()
	check(rules.players.map(func(p): return p.water) == waters, "there is no income")

func _ready_at_base_and_center() -> void:
	var rules = _drafted()
	var unit: Dictionary = rules.players[0].units[0]
	rules._remove(0, unit, true)
	check(unit in rules.players[0].recover, "a defeated unit waits to recover")
	check(rules.legal_order(0, "Mobilize", rules.BASES[0]) and not rules.legal_order(0, "Mobilize", rules.BASES[1]), "Mobilize may go on your own base")
	rules.phase = "resolve"
	rules.active = 0
	rules.stacks[rules.BASES[0]].append({"seat": 0, "action": "Mobilize", "at": rules.BASES[0]})
	rules.reveal(rules.BASES[0])
	check(rules.phase == "ready", "Mobilize on your base readies defeated units")
	check(Moves.legal(rules).any(func(m): return m.kind == "ready"), "readying is a legal move")
	rules.ready_units([unit.id])
	check(unit in rules.players[0].units and unit.at == rules.BASES[0], "the readied unit returns to base this round")
	# Free return at the next round still works.
	var other: Dictionary = rules.players[0].units[0]
	rules._remove(0, other, true)
	rules.phase = "score"
	rules.next_round()
	check(other in rules.players[0].units, "defeated units return free at the start of the next round")
	# Center bonus.
	check(rules.field_points(rules.CENTER) == int(rules.fields[rules.CENTER].vp) + 1 and rules.field_points(0) == int(rules.fields[0].vp), "the center battlefield scores one extra point")

func _produce_cards() -> void:
	var rules = _drafted()
	var player: Dictionary = rules.players[0]
	rules.add_unit(0, "Recruiter", rules.BASES[0])
	rules.add_unit(0, "Drill Instructor", rules.BASES[0])
	player.support.append_array(["Drifter Camp", "Smithy", "Dowser's Bathhouse"])
	var hand := [player.arm, player.sh, player.drifters]
	rules._produce(0)
	check(player.drifters == hand[2] + 2 and player.arm == hand[0] + 2 and player.sh == hand[1] + 1, "Produce adds Drifters, Might and Shields to hand")
	# Pipewalker steps to an adjacent location.
	var walker: Dictionary = rules.add_unit(0, "Pipewalker", rules.BASES[0])
	rules.active = 0
	rules._produce_choices()
	check(rules.phase == "produce_move" and rules.can_produce_shift(walker.id, 0), "Pipewalker may step from base to a battlefield")
	check(not rules.can_produce_shift(player.units[0].id, 0), "other units can't move without Pack Beasts")
	rules.produce_shift(walker.id, 0)
	check(walker.at == 0 and walker.id not in rules.pipe_moves, "each Pipewalker steps once")
	# Scrap Dealer digs for gear.
	rules = _drafted()
	rules.add_unit(0, "Scrap Dealer", rules.BASES[0])
	rules.active = 0
	rules.players[0].water = 10
	rules._produce_choices()
	check(rules.phase == "dealer" and rules.cards[rules.dealer].kind == "gear", "Scrap Dealer reveals Support cards until a gear")
	var gear: String = rules.dealer
	rules.dealer_choice(true)
	check(rules.players[0].gear.has(gear) and rules.players[0].water == 10 - int(rules.cards[gear].cost), "the found gear can be bought for its price")
	# Ration Line and Scrapyard trigger on other purchases.
	rules = _drafted()
	rules.players[0].support.append_array(["Ration Line", "Scrapyard"])
	rules.phase = "shop"
	rules.active = 0
	rules.order = {"seat": 0, "action": "Shop", "at": rules.BASES[0]}
	rules.buys = 2
	rules.players[0].water = 20
	rules.choose_shop_tier(1)
	rules.buy(rules.shop_offers().size() - 1, -1)
	check(rules.players[0].drifters == 1 and rules.players[0].arm == 1, "Ration Line and Scrapyard trigger on a purchase")
	# Trading Post discounts the first purchase.
	rules = _drafted()
	rules.use_fields(["Trading Post", "The Yard", "Pipe Spigot"])
	rules.add_unit(0, "Slinger", 0)
	rules.phase = "shop"
	rules.active = 0
	rules.shop_purchases = 0
	check(rules.shop_price(rules.HARVESTER) == int(rules.cards[rules.HARVESTER].cost) - 1, "Trading Post cuts the first purchase by 1")
	rules.shop_purchases = 1
	check(rules.shop_price(rules.HARVESTER) == int(rules.cards[rules.HARVESTER].cost), "only the first purchase is cut")

# Resolves a battle between two map lineups; returns the result.
func _fight(a: Array, b: Array):
	var rules = Rules.new(10, 1)
	var state := {"map_mode": true, "first": 0, "round": 1, "raid": false, "raid_attacker": 0,
		"players": [{"caravan": {}}, {"caravan": {}}], "labels": ["You", "Rival"], "scores": [0, 0], "phase": "battle"}
	var lineups := []
	var serial := 0
	for side in [a, b]:
		var lineup := []
		for entry in side:
			serial += 1
			var e: Dictionary = entry.duplicate() if entry is Dictionary else {"name": entry}
			if not e.has("map_id"): e.map_id = serial
			lineup.append(e)
		lineups.append(lineup)
	return Battle.new().resolve(state, lineups, rules.combat)

func _said(result: Dictionary, words: String) -> bool:
	for frame in result.frames:
		for line in frame.lines:
			if words in line: return true
	return false

func _battle_abilities() -> void:
	var r = _fight(["Pipewalker", "Dowser Initiate"], ["Ambusher"])
	check(_said(r, "Dowser Initiate gives You’s Pipewalker 1 Might"), "Dowser Initiate gives Might equal to its power")
	r = _fight(["Ambusher", "Namaki Spearfisher"], ["Pipewalker", "Drifter"])
	check(_said(r, "Namaki Spearfisher deals 2 damage to Rival’s Pipewalker"), "Namaki Spearfisher hits the foremost enemy")
	r = _fight(["Dread-Mount"], ["Drifter", "Drifter"])
	check(_said(r, "Lethal defeats Rival’s Drifter") and r.winner == 0, "Dread-Mount defeats weaker enemy units")
	r = _fight(["Drifter", "Namaki Interceptor"], ["Ambusher", "Slinger"])
	check(_said(r, "silences Rival’s Ambusher") and _said(r, "silences Rival’s Slinger"), "Namaki Interceptor silences both enemy units")
	check(not _said(r, "Ambusher gives"), "a silenced unit's Charge does not trigger")
	r = _fight(["Sellsword"], ["Drifter", "Drifter"])
	check(r.bounty[0] >= 1, "Sellsword earns water for defeating an enemy")
	r = _fight(["Fencer"], [{"name": "Pipewalker", "gear": "Battle Axe", "arm": 2}])
	check(r.map_discarded[1] == ["Battle Axe"], "Fencer discards the enemy charger's gear")
	r = _fight([{"name": "Master Swordsman", "gear": "Zweihander", "extra": ["Lance", "Battle Axe"]}], [{"name": "Namaki Warrior"}, "Brawler"])
	check(r.winner == 0, "Master Swordsman carries three gear")
	r = _fight(["Skeleton", "Pipewalker"], ["Pipewalker"])
	check(_said(r, "You’s Skeleton is defeated"), "Skeleton with no defeated allies has no power")
	r = _fight(["Drifter", "Outrider Drifter"], ["Brawler"])
	check(_said(r, "Outrider Drifter swaps places"), "Outrider Drifter swaps with the charging unit")
	r = _fight(["Tactician", "Slinger", "Pipewalker"], ["Brawler", "Brawler"])
	check(_said(r, "Tactician sends You’s Slinger to the back"), "Tactician sends the revealed unit to the back")
	r = _fight([{"name": "Drifter", "gear": "Katana"}], ["Pipewalker"])
	check(_said(r, "Katana gives You’s Drifter 2 Might"), "Katana grants a Charge for 2 Might")
	r = _fight([{"name": "Drifter", "gear": "Zweihander"}], ["Brawler"])
	check(r.winner == 0, "Zweihander gives +3 power")
	r = _fight(["Sump Underdog"], ["Brawler"])
	check(_said(r, "Sump Underdog gives You’s Sump Underdog 2 Might"), "Sump Underdog gains Might against a stronger charger")
	r = _fight(["Twin Drifters"], ["Pipewalker"])
	check(_said(r, "adds a Drifter to the front"), "Twin Drifters adds a Drifter")
	r = _fight([{"name": "Ambusher", "gear": "Dowser's Blessing"}], ["Pipewalker"])
	check(_said(r, "Ambusher gives You’s Ambusher 2 Might") and r.frames.any(func(f): return f.lines.filter(func(l): return "Ambusher gives" in l).size() == 2), "Dowser's Blessing triggers a Charge twice")

func _formation_draft() -> void:
	var Draft = preload("res://mobilize_draft.gd")
	var rules = _drafted()
	var swordsman: Dictionary = rules.add_unit(0, "Master Swordsman", 0)
	var other: Dictionary = rules.add_unit(0, "Slinger", 0)
	var draft = Draft.new()
	draft.configure_map(rules.combat, [swordsman, other], {"arm": 0, "sh": 0, "rec": 2}, ["Lance", "Battle Axe", "Katana", "Buckler"])
	check(draft.available("Drifter") == 2 and draft.add("Drifter", 2) and draft.available("Drifter") == 1, "hand Drifters can join a map lineup")
	check(not draft.add("Pipewalker", 0), "only committed units and hand Drifters join")
	check(draft.attach("Lance", 0) and draft.attach("Battle Axe", 0) and draft.attach("Katana", 0), "Master Swordsman equips three gear")
	check(not draft.attach("Buckler", 0), "a fourth gear is refused")
	check(draft.attach("Buckler", 1) and not draft.attach("Lance", 1), "other units keep one gear")
	check(draft.power(draft.deck[0]) == 3 + 1 + 1, "extra gear adds power on the draft screen")
	var rules2 = _drafted()
	rules2.players[0].drifters = 1
	rules2.players[0].gear = ["Lance", "Battle Axe"]
	var unit: Dictionary = rules2.add_unit(0, "Master Swordsman", rules2.BASES[0])
	rules2.add_unit(1, "Drifter", 0)
	rules2.battle = {"at": 0, "attacker": 0, "armies": [[unit], rules2.at(1, 0)]}
	rules2.phase = "formation"
	var state: Dictionary = rules2.enter_battle([[{"name": "Master Swordsman", "map_id": unit.id, "gear": "Lance", "extra": ["Battle Axe"], "arm": 0, "sh": 0}, {"name": "Drifter", "arm": 0, "sh": 0}], [{"name": "Drifter", "map_id": rules2.at(1, 0)[0].id, "arm": 0, "sh": 0}]], true)
	check(rules2.players[0].drifters == 0 and rules2.players[0].gear.is_empty(), "entering battle spends the hand Drifter and gear")
	rules2.finish_battle(state.battle)
	check(unit.gear == "Lance" and unit.extra == ["Battle Axe"], "Master Swordsman keeps both gear after winning")
	check(rules2.at(0, 0).size() == 2, "a surviving hand Drifter stays on the won battlefield")
