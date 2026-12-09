extends RefCounted

const Battle = preload("res://battle_rules.gd")
const Shop = preload("res://shop_rules.gd")
const CAP := 5
const UPGRADE_COSTS := {2: 2, 3: 3}
const BASES := [3, 4]
const ACTIONS := ["Shop", "Mobilize", "Produce"]
const ORDERS_PER_ROUND := 4
const SEATS := ["You", "Rival"]
# The tierless support-and-gear deck (supplies[SUPPORT_DECK - 1]). It is never
# drawn as a Shop deck: SUPPORT_ROW of its cards lie face up and are offered in
# every Shop; a bought card is replaced at once, and at round end the unbought
# row goes to the bottom of the deck and a fresh row is dealt.
const SUPPORT_DECK := 4
const SUPPORT_ROW := 4
# Unit decks a Shop can draw from.
const DECKS := [1, 2, 3]
# No income: water comes from Produce (PRODUCE_WATER plus Produce effects).
const START_WATER := 2
const PRODUCE_WATER := 2
# Opening draft: DRAFT_SIZE Tier 1 cards face up, picked in snake order
# (first player, other, other, first). Players start with no other units.
const DRAFT_SIZE := 4
const DRAFT_ORDER := [0, 1, 1, 0]
# The center battlefield (location 1) scores one extra point for its holder.
const CENTER := 1
const CENTER_BONUS := 1
# The Moisture Harvester has its own unlimited pile, open in every Shop.
const HARVESTER := "Moisture Harvester"
# Each match deals this many battlefields at random from the catalog's six.
const FIELD_COUNT := 3

var data: Dictionary
var cards := {}
var combat := {}
var fields := []
var players := []
var stacks := [[], [], [], [], []]
# Shop decks: units by tier (1-3), and one tierless deck of support and gear.
var supplies := [[], [], [], []]
var shop_purchases := 0
var shop_sold := false
var shop_fallback := false
var produce_moves := 0
# Pipewalkers that may still step to an adjacent location this Produce.
var pipe_moves := []
# Scrap Dealer: the gear found on the current dig, and digs still to make.
var dealer := ""
var dealer_left := 0
# Opening draft: cards still on offer and how many picks were made.
var draft := []
var draft_pick := 0
# The face-up Support row.
var support_row := []
var offers := []
var shop_tier := 0
var round_number := 0
var target := 10
var first := 0
var active := 0
var phase := "planning"
var order := {}
var battle := {}
var scores := [0, 0]
var round_points := []
var winner := -1
var buys := 0
var note := ""
var next_id := 0
# Orders revealed this round, per seat. Public information.
var revealed_orders := [[], []]
var rng := RandomNumberGenerator.new()

# Catalog data never changes during a match, so every rules copy (including the
# thousands the rival's search makes) shares one parsed copy.
static var _shared := {}

func _init(goal: = 10, seed_value: = 0, blank: = false):
	target = goal
	_load_shared()
	if blank: return
	if seed_value == 0: rng.randomize()
	else: rng.seed = seed_value
	for card in data.cards:
		if int(card.tier) in [1, 2, 3]:
			var deck: int = int(card.tier) - 1 if card.kind == "unit" else SUPPORT_DECK - 1
			for copy in int(card.copies): supplies[deck].append(card.name)
	for deck in supplies:
		for index in range(deck.size() - 1, 0, -1):
			var other := rng.randi_range(0, index)
			var name = deck[index]
			deck[index] = deck[other]
			deck[other] = name
	_deal_fields()
	for seat in 2:
		players.append({"water": START_WATER, "units": [], "recover": [], "support": [],
			"gear": [], "discard": [], "arm": 0, "sh": 0, "drifters": 0, "orders": {}, "unlocked_tier": 1})
	_deal_support_row()
	for pick in mini(DRAFT_SIZE, supplies[0].size()): draft.append(supplies[0].pop_front())
	phase = "draft"
	active = first
	if draft.is_empty(): _begin_round()

# One opening pick for the active seat; the next picker follows DRAFT_ORDER.
func draft_unit(index: int) -> bool:
	if phase != "draft" or index < 0 or index >= draft.size(): return false
	var name: String = draft.pop_at(index)
	add_unit(active, name, BASES[active])
	note = "%s drafted %s." % [SEATS[active], name]
	draft_pick += 1
	if draft.is_empty() or draft_pick >= DRAFT_ORDER.size():
		supplies[0].append_array(draft)
		draft.clear()
		_begin_round()
	else: active = first if DRAFT_ORDER[draft_pick] == 0 else 1 - first
	return true

func _deal_support_row() -> void:
	var deck: Array = supplies[SUPPORT_DECK - 1]
	while support_row.size() < SUPPORT_ROW and not deck.is_empty(): support_row.append(deck.pop_front())

# Round end: the unbought row goes under the Support deck and a new row is dealt.
func _rotate_support_row() -> void:
	supplies[SUPPORT_DECK - 1].append_array(support_row)
	support_row.clear()
	_deal_support_row()

# Points a held battlefield scores at round end.
func field_points(location: int) -> int:
	return int(fields[location].vp) + (CENTER_BONUS if location == CENTER else 0)

func holds_field(seat: int, field_name: String) -> bool:
	for location in fields.size():
		if fields[location].name == field_name and control(location) == seat: return true
	return false

func _load_shared() -> void:
	if _shared.is_empty():
		var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map_catalog.json"))
		var by_name := {}
		var old_shop := Shop.new()
		old_shop._load_catalog()
		var specs: Dictionary = old_shop.cards.duplicate(true)
		for card in catalog.cards:
			by_name[card.name] = card
			if card.kind in ["unit", "gear"]:
				var spec: Dictionary = specs.get(card.name, {}).duplicate()
				spec.merge({"group": "units" if card.kind == "unit" else "buildings", "name": card.name}, true)
				if card.kind == "unit": spec.p = [int(card.power)]
				else:
					spec.gear = true
					if card.has("gear_value"): spec.lv = [int(card.gear_value)]
				if card.has("ability_value"): spec.v = [int(card.ability_value)]
				specs[card.name] = spec
		for name in ["arm", "sh"]:
			specs[name] = specs.get(name, {}).merged({"name": name, "group": "tokens",
				"map_art": by_name["Might" if name == "arm" else "Shield"].art})
		for name in by_name:
			if specs.has(name):
				specs[name].map_art = by_name[name].art
				specs[name].text = by_name[name].text
		_shared = {"data": catalog, "cards": by_name, "combat": specs}
	data = _shared.data
	cards = _shared.cards
	combat = _shared.combat

# Deals FIELD_COUNT battlefields, in random order, from all of them.
func _deal_fields() -> void:
	var pool: Array = data.fields.duplicate()
	for index in range(pool.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var held = pool[index]
		pool[index] = pool[other]
		pool[other] = held
	fields = pool.slice(0, FIELD_COUNT)

# Sets the battlefields by name, left to right (tests and fixed setups).
func use_fields(names: Array) -> void:
	fields = []
	for name in names:
		for field in data.fields:
			if field.name == name: fields.append(field)

# Battlefields where a Shop order may go (Namak River refuses Shop).
func allows_shop(location: int) -> bool:
	return location < fields.size() and fields[location].name != "Namak River"

# The held Pipe Spigots that add water when this seat Produces.
func water_fields(seat: int) -> Array:
	var result := []
	for location in fields.size():
		if fields[location].name == "Pipe Spigot" and control(location) == seat: result.append(location)
	return result

# A full, independent copy of the match for simulation. Catalog data is shared;
# everything that changes during play is copied, and the battle's armies point
# at the copy's own units.
func clone():
	var copy = get_script().new(target, 0, true)
	copy.fields = fields.duplicate()
	copy.players = players.duplicate(true)
	copy.stacks = stacks.duplicate(true)
	copy.supplies = supplies.duplicate(true)
	copy.offers = offers.duplicate()
	copy.support_row = support_row.duplicate()
	copy.draft = draft.duplicate()
	copy.pipe_moves = pipe_moves.duplicate()
	copy.order = order.duplicate(true)
	copy.scores = scores.duplicate()
	copy.round_points = round_points.duplicate(true)
	copy.revealed_orders = revealed_orders.duplicate(true)
	for key in ["shop_purchases", "shop_sold", "shop_fallback", "produce_moves", "shop_tier", "round_number",
			"first", "active", "phase", "winner", "buys", "note", "next_id", "dealer", "dealer_left", "draft_pick"]:
		copy.set(key, get(key))
	copy.rng.seed = rng.seed
	copy.rng.state = rng.state
	if not battle.is_empty():
		copy.battle = {"at": battle.at, "attacker": battle.attacker, "armies": [[], []]}
		for seat in 2:
			for unit in battle.armies[seat]:
				for own in copy.players[seat].units:
					if own.id == unit.id: copy.battle.armies[seat].append(own)
	return copy

func add_unit(seat: int, name: String, at: int) -> Dictionary:
	next_id += 1
	var unit := {"id": next_id, "name": name, "at": at, "gear": "", "extra": []}
	players[seat].units.append(unit)
	return unit

func at(seat: int, location: int) -> Array:
	return players[seat].units.filter( func(unit): return unit.at == location)

func control(location: int) -> int:
	if location >= 3: return BASES.find(location)
	for seat in 2:
		if not at(seat, location).is_empty(): return seat
	return -1

func location_name(location: int) -> String:
	if location < 3: return fields[location].name
	return "Your base" if location == BASES[0] else "Rival base"

func inspection_glossary() -> Dictionary:
	var glossary: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://inspect_keywords.json"))
	glossary.entries["c:Field"].text = cards["Moisture Harvester"].text
	glossary.entries["c:Recruit"].text = "A 1-Power token. Defeated Drifters are removed permanently."
	glossary.entries["Income"].text = "There is no income: water comes from Produce. Unspent water carries over."
	glossary.entries["City"].name = "Holdings"
	glossary.entries["City"].text = "Supports and spare Gear are kept at your base. You can hold up to five supports."
	glossary.entries["Token"].text = "A card or marker granted by an effect. Drifter tokens occupy a normal unit slot."
	glossary.entries["Mobilize"].text = "Moves units from your base or a neighboring battlefield. Moving into enemy units starts a fight. On your base, it readies your defeated units now instead of next round."
	glossary.entries["Shop"].text = "Draw from one unlocked unit tier; the four face-up Support cards and the Moisture Harvester pile are always on offer too. A Shop at a lost forward position falls back to base with one buy."
	glossary.entries["Produce"] = {"name": "Produce", "text": "Resolve your Produce effects, including cards at base and any battlefield you control that grants water."}
	glossary.entries["On My Death"] = {"name": "On My Defeat", "text": "Triggers when this unit is defeated in battle."}
	for title in cards:
		var terms: Array = glossary.cards.get(title, []).filter( func(word): return word not in ["Level", "c:Training"])
		if str(cards[title].text).begins_with("Produce:") and "Produce" not in terms: terms.push_front("Produce")
		glossary.cards[title] = terms
	return glossary

func legal_order(seat: int, action: String, location: int) -> bool:
	if action not in ACTIONS or location < 0 or location >= stacks.size(): return false
	if action == "Produce": return location == BASES[seat]
	if action == "Shop": return location == BASES[seat] or allows_shop(location)
	return location < 3 or location == BASES[seat]

func place(action: String, location: int) -> bool:
	if phase != "planning" or not legal_order(active, action, location): return false
	var order_pool: Dictionary = players[active].orders
	if order_pool[action] <= 0: return false
	order_pool[action] -= 1
	stacks[location].append({"seat": active, "action": action, "at": location})
	active = 1 - active
	if stacks.reduce( func(total, stack): return total + stack.size(), 0) == 2 * ORDERS_PER_ROUND:
		phase = "resolve"
		active = first
		_skip_blocked()
	return true

func exposed(seat: int) -> Array:
	var result := []
	for location in stacks.size():
		if not stacks[location].is_empty() and stacks[location].back().seat == seat:
			result.append(location)
	return result

func _skip_blocked() -> void :
	if not exposed(active).is_empty(): return
	active = 1 - active
	if exposed(active).is_empty(): _score_round()

func reveal(location: int) -> bool:
	if phase != "resolve" or location not in exposed(active): return false
	order = stacks[location].pop_back()
	revealed_orders[active].append(order.action)
	match order.action:
		"Produce":
			note = "%s produced %d water." % [SEATS[active], _produce(active)]
			_produce_choices()
		"Shop":
			var lost := location < 3 and control(location) != active
			if lost: order.at = BASES[active]
			buys = 1 if lost else 2 + players[active].support.count("Mobile Workshop")
			offers.clear()
			shop_tier = 0
			shop_purchases = 0
			shop_sold = false
			shop_fallback = lost
			phase = "shop"
			note = "Forward Shop lost. One buy at base." if lost else ""
		"Mobilize":
			note = ""
			phase = "ready" if location == BASES[active] else "move"
			if phase == "ready" and ready_room() == 0: finish_order()
	return true

func _produce(seat: int) -> int:
	var player: Dictionary = players[seat]
	var gain: int = PRODUCE_WATER + player.support.count("Moisture Harvester") + water_fields(seat).size()
	var units := {}
	for unit in player.units: units[unit.name] = int(units.get(unit.name, 0)) + 1
	if "Moisture Harvester" in player.support: gain += int(units.get("Dew Collector", 0))
	player.arm += player.support.count("Smithy") + player.support.count("Training Yard") + int(units.get("Drill Instructor", 0))
	player.sh += player.support.count("Dowser's Bathhouse")
	player.drifters += player.support.count("Drifter Camp") + player.support.count("Training Yard") + int(units.get("Recruiter", 0))
	if holds_field(seat, "Sump Tenement District"): player.drifters += 1
	gain += player.support.count("Wind Farm") * 2
	for card in player.support.duplicate():
		if card == "Altar of Sublimation" and _sacrifice_highest(seat): gain += 4
	player.water += gain
	return gain

# After a Produce: Scrap Dealer digs, then Pipewalker and Pack Beasts moves.
func _produce_choices() -> void:
	var player: Dictionary = players[active]
	dealer_left = player.units.filter(func(unit): return unit.name == "Scrap Dealer").size()
	pipe_moves = player.units.filter(func(unit): return unit.name == "Pipewalker").map(func(unit): return unit.id)
	produce_moves = 2 * player.support.count("Pack Beasts")
	_next_produce_choice()

func _next_produce_choice() -> void:
	while dealer_left > 0:
		dealer_left -= 1
		if _dig_for_gear():
			phase = "dealer"
			return
	if not pipe_moves.is_empty() or produce_moves > 0: phase = "produce_move"
	else: finish_order()

# Scrap Dealer: reveal Support cards until a gear; the others go under the deck.
func _dig_for_gear() -> bool:
	var deck: Array = supplies[SUPPORT_DECK - 1]
	var passed := []
	dealer = ""
	while not deck.is_empty():
		var name: String = deck.pop_front()
		if cards[name].kind == "gear":
			dealer = name
			break
		passed.append(name)
	deck.append_array(passed)
	if not dealer.is_empty(): note = "Scrap Dealer found %s." % dealer
	return not dealer.is_empty()

# Buy (or pass on) the gear Scrap Dealer found. A passed gear goes under the deck.
func dealer_choice(take: bool) -> bool:
	if phase != "dealer": return false
	var player: Dictionary = players[active]
	var cost := int(cards[dealer].cost)
	if take:
		if player.water < cost: return false
		player.water -= cost
		player.gear.append(dealer)
		note = "%s bought %s from the Scrap Dealer." % [SEATS[active], dealer]
	else: supplies[SUPPORT_DECK - 1].append(dealer)
	dealer = ""
	_next_produce_choice()
	return true

# Mobilize on your own base: ready defeated units now, up to the base's room.
func ready_room() -> int:
	return mini(players[active].recover.size(), maxi(0, CAP - at(active, BASES[active]).size()))

func ready_units(ids: Array) -> bool:
	if phase != "ready" or ids.is_empty() or ids.size() > ready_room(): return false
	var player: Dictionary = players[active]
	var chosen: Array = player.recover.filter(func(unit): return unit.id in ids)
	if chosen.size() != ids.size(): return false
	for unit in chosen:
		player.recover.erase(unit)
		unit.at = BASES[active]
		player.units.append(unit)
	note = "%s readied %d unit%s." % [SEATS[active], chosen.size(), "" if chosen.size() == 1 else "s"]
	finish_order()
	return true

# Unit tiers open as they are unlocked; the Support deck is always open.
func shop_access(tier: int) -> bool:
	return tier >= 1 and tier <= int(players[active].unlocked_tier) and tier in DECKS

func deck_name(tier: int) -> String:
	return "Support" if tier == SUPPORT_DECK else "Tier %d" % tier

func upgrade_cost() -> int:
	var cost: int = UPGRADE_COSTS.get(int(players[active].unlocked_tier) + 1, 0)
	# Trading Post: the first purchase of a Shop, upgrades included, costs 1 less (minimum 1).
	if cost > 1 and holds_field(active, "Trading Post"): cost -= 1
	return cost

func can_upgrade_shop() -> bool:
	var cost := upgrade_cost()
	return phase == "shop" and shop_tier == 0 and not shop_sold and not shop_fallback and cost > 0 and players[active].water >= cost

func upgrade_shop() -> bool:
	if not can_upgrade_shop(): return false
	var player: Dictionary = players[active]
	player.water -= upgrade_cost()
	player.unlocked_tier += 1
	note = "%s upgraded to Tier %d." % [SEATS[active], player.unlocked_tier]
	finish_order()
	return true

func choose_shop_tier(tier: int) -> bool:
	if phase != "shop" or shop_tier != 0 or not shop_access(tier): return false
	shop_tier = tier
	var deck: Array = supplies[tier - 1]
	for draw in mini(5 + players[active].support.count("The Fence"), deck.size()): offers.append(deck.pop_front())
	return true

func shop_offers() -> Array:
	if shop_tier == 0: return []
	var result := offers.duplicate()
	result.append_array(support_row)
	# The Moisture Harvester pile is always the last offer.
	result.append(HARVESTER)
	return result

func shop_price(name: String) -> int:
	var discount: int = players[active].support.count("The Fence") if shop_purchases == 0 else 0
	var price := maxi(0, int(cards[name].cost) - discount)
	if shop_purchases == 0 and price > 1 and holds_field(active, "Trading Post"): price -= 1
	return price

func buy(index: int, replace_id: = -1) -> bool:
	if phase != "shop" or buys <= 0: return false
	var available := shop_offers()
	if index < 0 or index >= available.size(): return false
	var card: Dictionary = cards[available[index]]
	var player: Dictionary = players[active]
	var cost := shop_price(card.name)
	if player.water < cost: return false
	match card.kind:
		"unit":
			var roster := at(active, order.at)
			if roster.size() >= CAP:
				var replacements := roster.filter( func(unit): return unit.id == replace_id)
				if replacements.is_empty(): return false
				_remove(active, replacements[0], false)
			add_unit(active, card.name, order.at)
		"support":
			if player.support.size() >= CAP:
				if replace_id < 0 or replace_id >= player.support.size(): return false
				player.discard.append(player.support.pop_at(replace_id))
			player.support.append(card.name)
		"gear": player.gear.append(card.name)
	player.water -= cost
	shop_purchases += 1
	buys -= 1
	# "When you buy another card": supports owned before this purchase.
	var owned_before: Array = player.support.duplicate()
	if card.kind == "support": owned_before.erase(card.name)
	player.drifters += owned_before.count("Ration Line")
	player.arm += owned_before.count("Scrapyard")
	if index < offers.size(): offers.remove_at(index)
	elif index < offers.size() + support_row.size():
		var spot := index - offers.size()
		var deck: Array = supplies[SUPPORT_DECK - 1]
		if deck.is_empty(): support_row.remove_at(spot)
		else: support_row[spot] = deck.pop_front()
	note = "%s bought %s." % [SEATS[active], card.name]
	return true

func sell(unit_id: int) -> bool:
	if phase != "shop": return false
	var player: Dictionary = players[active]
	for unit in at(active, BASES[active]) + player.recover:
		if unit.id == unit_id:
			_remove(active, unit, false)
			shop_sold = true
			var income: int = 1 + player.support.count("The Bazaar")
			player.water += income
			player.arm += player.support.count("Scrapyard")
			note = "Sold %s for %d water." % [unit.name, income]
			return true
	return false

func origins(seat: int, destination: int) -> Array:
	return players[seat].units.filter( func(unit):
		return unit.at == BASES[seat] or (unit.at < 3 and absi(unit.at - destination) == 1))

func move(ids: Array, keep: Array = []) -> bool:
	if phase != "move" or ids.is_empty() or ids.size() > CAP: return false
	var army := origins(active, order.at).filter( func(unit): return unit.id in ids)
	if army.size() != ids.size(): return false
	var enemy := at(1 - active, order.at)
	if not enemy.is_empty():
		battle = {"at": order.at, "attacker": active, "armies": [[], []]}
		battle.armies[active] = army
		battle.armies[1 - active] = enemy
		phase = "formation"
		return true
	var combined := at(active, order.at) + army
	if combined.size() > CAP:
		if keep.size() != CAP or combined.filter( func(unit): return unit.id in keep).size() != CAP: return false
		for unit in combined:
			if unit.id not in keep: _remove(active, unit, true)
		combined = combined.filter( func(unit): return unit.id in keep)
	for unit in combined: unit.at = order.at
	note = "%s moved to %s." % [SEATS[active], location_name(order.at)]
	finish_order()
	return true

func _remove(seat: int, unit: Dictionary, defeated: bool) -> void :
	var player: Dictionary = players[seat]
	player.units.erase(unit)
	player.recover.erase(unit)
	if defeated and unit.name != "Drifter":
		if phase == "battle" and "Infirmary Tent" in player.support and at(seat, BASES[seat]).size() < CAP:
			unit.at = BASES[seat]
			player.units.append(unit)
		else: player.recover.append(unit)
	else:
		if unit.name != "Drifter": player.discard.append(unit.name)
		if not unit.gear.is_empty(): player.gear.append(unit.gear)
		player.gear.append_array(unit.extra)
		unit.gear = ""
		unit.extra = []

func finish_order() -> void :
	if phase == "shop":
		if shop_tier > 0: supplies[shop_tier - 1].append_array(offers)
		offers.clear()
	produce_moves = 0
	pipe_moves.clear()
	dealer = ""
	dealer_left = 0
	phase = "resolve"
	order = {}
	active = 1 - active
	_skip_blocked()

func battle_bonuses(seat: int) -> Dictionary:
	var amount := {"arm": 0, "sh": 0}
	match fields[battle.at].name:
		"The Ribs":
			if seat == battle.attacker and battle.armies[seat].size() <= 2: amount.arm = 2
		"The Yard": amount.arm = 1
		"The Great Crossing":
			if seat != battle.attacker: amount.sh = 1
	return amount

func enter_battle(formations: Array, quick: = false) -> Dictionary:
	var state := {"map_mode": true, "first": first, "round": round_number, "raid": false,
		"raid_attacker": battle.attacker, "players": [{"caravan": {}}, {"caravan": {}}],
		"labels": SEATS, "scores": scores, "phase": "battle"}
	state.battlefield = location_name(battle.at)
	for seat in 2:
		var player: Dictionary = players[seat]
		var pool: Array = player.gear.duplicate()
		var bonus := battle_bonuses(seat)
		for unit in battle.armies[seat]:
			if not unit.gear.is_empty(): pool.append(unit.gear)
			pool.append_array(unit.extra)
		var spent := {"arm": 0, "sh": 0}
		for entry in formations[seat]:
			for token in spent: spent[token] += entry.get(token, 0)
			if int(entry.get("map_id", -1)) < 0:
				# A Drifter from hand joins this battle.
				player.drifters = maxi(0, int(player.drifters) - 1)
				pool.erase(entry.get("gear", ""))
				for extra in entry.get("extra", []): pool.erase(extra)
				continue
			var unit: Dictionary = battle.armies[seat].filter( func(candidate): return candidate.id == entry.map_id)[0]
			unit.gear = entry.get("gear", "")
			unit.extra = entry.get("extra", []).duplicate()
			pool.erase(unit.gear)
			for extra in unit.extra: pool.erase(extra)
		player.gear = pool
		for token in spent: player[token] -= maxi(0, spent[token] - bonus[token])
	var resolver := Battle.new()
	resolver.quick = quick
	state.battle = resolver.resolve(state, formations, combat)
	phase = "battle"
	return state

func finish_battle(result: Dictionary) -> void :
	if phase != "battle": return
	var field: int = battle.at
	var attacker: int = battle.attacker
	for seat in 2:
		var player: Dictionary = players[seat]
		var survivor_ids: Array = result.map_survivors[seat].map( func(unit): return unit.map_id)
		# Every army unit ends with the gear the battle left on it (Heirloom Blade
		# may have moved; Fencer may have discarded some).
		var final := {}
		for record in result.map_survivors[seat] + result.get("map_defeated", [[], []])[seat]:
			if record.map_id >= 0: final[record.map_id] = record
		for unit in battle.armies[seat]:
			if final.has(unit.id):
				unit.gear = final[unit.id].gear
				unit.extra = final[unit.id].get("extra", []).duplicate()
			if unit.id not in survivor_ids: _remove(seat, unit, true)
			elif seat == attacker and result.winner == attacker: unit.at = field
		for record in result.get("map_defeated", [[], []])[seat]:
			if record.map_id < 0:
				if not record.gear.is_empty(): player.gear.append(record.gear)
				player.gear.append_array(record.get("extra", []))
		for survivor in result.map_survivors[seat]:
			if survivor.map_id >= 0: continue
			if result.winner == seat and at(seat, field).size() < CAP:
				var token := add_unit(seat, "Drifter", field)
				token.gear = survivor.gear
				token.extra = survivor.get("extra", []).duplicate()
			else:
				if not survivor.gear.is_empty(): player.gear.append(survivor.gear)
				player.gear.append_array(survivor.get("extra", []))
		player.discard.append_array(result.get("map_discarded", [[], []])[seat])
		player.water += int(result.get("bounty", [0, 0])[seat])
	note = result.reason
	battle.clear()
	finish_order()

func _score_round() -> void :
	round_points.clear()
	for location in fields.size():
		var seat := control(location)
		var points := field_points(location) if seat >= 0 else 0
		round_points.append({"at": location, "seat": seat, "points": points})
		if seat >= 0: scores[seat] += points
	if scores[0] != scores[1] and maxi(scores[0], scores[1]) >= target:
		winner = 0 if scores[0] > scores[1] else 1
	phase = "score"

func recovering(seat: int) -> Array:
	return at(seat, BASES[seat]) + players[seat].recover

func next_round(keep: Array = []) -> bool:
	if phase != "score" or winner >= 0: return false
	var home := recovering(0)
	if home.size() > CAP and (keep.size() != CAP or home.filter( func(u): return u.id in keep).size() != CAP): return false
	for seat in 2:
		var candidates := recovering(seat)
		var choices := keep if seat == 0 else strongest(candidates, CAP).map( func(u): return u.id)
		for unit in candidates:
			if candidates.size() > CAP and unit.id not in choices:
				_remove(seat, unit, false)
			elif unit in players[seat].recover:
				players[seat].recover.erase(unit)
				unit.at = BASES[seat]
				players[seat].units.append(unit)
	first = 1 - first
	_rotate_support_row()
	_begin_round()
	return true

func _begin_round() -> void :
	round_number += 1
	active = first
	revealed_orders = [[], []]
	phase = "planning"
	note = ""
	for seat in 2:
		players[seat].orders = {"Shop": 2, "Mobilize": 2, "Produce": 2}

func strongest(units: Array, limit: = CAP) -> Array:
	var ranked := units.duplicate()
	ranked.sort_custom( func(a, b): return strength(a) > strength(b))
	return ranked.slice(0, limit)

func strength(unit: Dictionary) -> int:
	var total := int(cards[unit.name].power) + (int(cards[unit.gear].power) if cards.has(unit.gear) else 0)
	for extra in unit.get("extra", []): total += int(cards[extra].power)
	return total

# Battlefields touch their neighbors; your base touches every battlefield.
func adjacent(seat: int, from: int, to: int) -> bool:
	if from == to: return false
	if from >= 3 or to >= 3: return (from == BASES[seat] or to == BASES[seat]) and mini(from, to) < 3
	return absi(from - to) == 1

# A Pipewalker step (adjacent, onto your ground or an empty battlefield) or a
# Pack Beasts move (between locations you control).
func _pipe_step(unit: Dictionary, destination: int) -> bool:
	if unit.id not in pipe_moves or not adjacent(active, unit.at, destination): return false
	return control(destination) in [-1, active]

func can_produce_shift(unit_id: int, destination: int) -> bool:
	if phase != "produce_move" or destination < 0 or destination >= stacks.size(): return false
	if at(active, destination).size() >= CAP: return false
	for unit in players[active].units:
		if unit.id == unit_id and unit.at != destination:
			return _pipe_step(unit, destination) or (produce_moves > 0 and control(destination) == active)
	return false

func produce_shift(unit_id: int, destination: int) -> bool:
	if not can_produce_shift(unit_id, destination): return false
	for unit in players[active].units:
		if unit.id == unit_id:
			if _pipe_step(unit, destination): pipe_moves.erase(unit.id)
			else: produce_moves -= 1
			unit.at = destination
			if produce_moves == 0 and pipe_moves.is_empty(): finish_order()
			return true
	return false

func _sacrifice_highest(seat: int) -> bool:
	var player: Dictionary = players[seat]
	var best := int(cards["Altar of Sublimation"].cost) - 1
	var picked := {}
	for unit in player.units + player.recover:
		if int(cards[unit.name].cost) > best:
			best = int(cards[unit.name].cost)
			picked = {"unit": unit}
	for zone in ["support", "gear"]:
		for index in player[zone].size():
			var name: String = player[zone][index]
			var cost := int(cards[name].cost)
			if cost > best:
				best = cost
				picked = {"zone": zone, "index": index}
	if picked.has("unit"): _remove(seat, picked.unit, false)
	elif picked.has("zone"): player.discard.append(player[picked.zone].pop_at(picked.index))
	else: return false
	return true
