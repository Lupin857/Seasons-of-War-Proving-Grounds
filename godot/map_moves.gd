extends RefCounted
# Every decision in Map vs. Rival as a plain move, shared by the game screen,
# the rival's search and the headless simulator, so all three play by the same
# code. A move is a Dictionary with a "kind":
#   draft {index} · place {action, at} · reveal {at} · upgrade · tier {tier}
#   buy {index, replace} · sell {id} · march {ids} · ready {ids} · shift {id, at}
#   dealer {take} · finish

const START_ORDERS := {"Shop": 2, "Mobilize": 2, "Produce": 2}

# Legal moves for the seat to act (rules.active). Moves with the same outcome
# (two copies of one card on offer, two identical units to sell) appear once.
static func legal(rules) -> Array:
	var seat: int = rules.active
	var player: Dictionary = rules.players[seat]
	var result := []
	match rules.phase:
		"draft":
			var picked := {}
			for index in rules.draft.size():
				if picked.has(rules.draft[index]): continue
				picked[rules.draft[index]] = true
				result.append({"kind": "draft", "index": index})
		"ready":
			for ids in ready_options(rules, seat): result.append({"kind": "ready", "ids": ids})
			result.append({"kind": "finish"})
		"dealer":
			if int(rules.cards[rules.dealer].cost) <= int(player.water): result.append({"kind": "dealer", "take": true})
			result.append({"kind": "dealer", "take": false})
		"planning":
			for action in rules.ACTIONS:
				if int(player.orders[action]) <= 0: continue
				for location in rules.stacks.size():
					if rules.legal_order(seat, action, location):
						result.append({"kind": "place", "action": action, "at": location})
		"resolve":
			for location in rules.exposed(seat): result.append({"kind": "reveal", "at": location})
		"shop":
			if rules.shop_tier == 0:
				if rules.can_upgrade_shop(): result.append({"kind": "upgrade"})
				for tier in rules.DECKS:
					if rules.shop_access(tier): result.append({"kind": "tier", "tier": tier})
			elif rules.buys > 0:
				var seen := {}
				var offers: Array = rules.shop_offers()
				for index in offers.size():
					var name: String = offers[index]
					if rules.shop_price(name) > int(player.water): continue
					for replace in _replacements(rules, name):
						var key := "%s/%s" % [name, replace]
						if seen.has(key): continue
						seen[key] = true
						result.append({"kind": "buy", "index": index, "replace": replace})
			var sold := {}
			for unit in rules.at(seat, rules.BASES[seat]) + player.recover:
				var key := "%s/%s" % [unit.name, unit.gear]
				if sold.has(key): continue
				sold[key] = true
				result.append({"kind": "sell", "id": unit.id})
			result.append({"kind": "finish"})
		"move":
			for ids in march_options(rules, seat, rules.order.at): result.append({"kind": "march", "ids": ids})
			result.append({"kind": "finish"})
		"produce_move":
			var shifts := {}
			for unit in player.units:
				for location in rules.stacks.size():
					if not rules.can_produce_shift(unit.id, location): continue
					var key := "%s/%s/%d/%d" % [unit.name, unit.gear, unit.at, location]
					if shifts.has(key): continue
					shifts[key] = true
					result.append({"kind": "shift", "id": unit.id, "at": location})
			result.append({"kind": "finish"})
	return result

static func _replacements(rules, name: String) -> Array:
	var seat: int = rules.active
	var player: Dictionary = rules.players[seat]
	var card: Dictionary = rules.cards[name]
	if card.kind == "unit":
		var roster: Array = rules.at(seat, rules.order.at)
		if roster.size() < rules.CAP: return [-1]
		var ids := []
		var names := {}
		for unit in roster:
			var key := "%s/%s" % [unit.name, unit.gear]
			if names.has(key): continue
			names[key] = true
			ids.append(unit.id)
		return ids
	if card.kind == "support" and player.support.size() >= rules.CAP:
		var indexes := []
		var names := {}
		for index in player.support.size():
			if names.has(player.support[index]): continue
			names[player.support[index]] = true
			indexes.append(index)
		return indexes
	return [-1]

# Groups of units worth marching: the strongest few of everything that can
# move, of the base alone, and of the base plus spare units (fields keep one).
static func march_options(rules, seat: int, destination: int) -> Array:
	var origins: Array = rules.strongest(rules.origins(seat, destination), 99)
	var base: Array = origins.filter(func(unit): return unit.at >= 3)
	var spare := base.duplicate()
	for location in rules.fields.size():
		var stationed: Array = origins.filter(func(unit): return unit.at == location)
		if stationed.size() > 1: spare.append_array(rules.strongest(stationed, stationed.size() - 1))
	spare = rules.strongest(spare, 99)
	var result := []
	var seen := {}
	for pool in [origins, base, spare]:
		for count in range(1, mini(pool.size(), rules.CAP) + 1):
			var ids: Array = pool.slice(0, count).map(func(unit): return unit.id)
			ids.sort()
			var key := str(ids)
			if seen.has(key): continue
			seen[key] = true
			result.append(ids)
	return result

# Defeated units worth readying at base: the strongest one, two, ... that fit.
static func ready_options(rules, seat: int) -> Array:
	var pool: Array = rules.strongest(rules.players[seat].recover, 99)
	var result := []
	for count in range(1, rules.ready_room() + 1):
		var ids: Array = pool.slice(0, count).map(func(unit): return unit.id)
		ids.sort()
		result.append(ids)
	return result

static func apply(rules, move: Dictionary) -> bool:
	match move.kind:
		"draft": return rules.draft_unit(move.index)
		"ready": return rules.ready_units(move.ids)
		"dealer": return rules.dealer_choice(move.take)
		"place": return rules.place(move.action, move.at)
		"reveal": return rules.reveal(move.at)
		"upgrade": return rules.upgrade_shop()
		"tier": return rules.choose_shop_tier(move.tier)
		"buy": return rules.buy(move.index, move.replace)
		"sell": return rules.sell(move.id)
		"march": return rules.move(move.ids, march_keep(rules, move.ids))
		"shift": return rules.produce_shift(move.id, move.at)
		"finish":
			rules.finish_order()
			return true
	return false

# When a march would crowd a held battlefield past five, the five strongest stay.
static func march_keep(rules, ids: Array) -> Array:
	var seat: int = rules.active
	var destination: int = rules.order.at
	if not rules.at(1 - seat, destination).is_empty(): return []
	var marching: Array = rules.origins(seat, destination).filter(func(unit): return unit.id in ids)
	var combined: Array = rules.at(seat, destination) + marching
	if combined.size() <= rules.CAP: return []
	return rules.strongest(combined, rules.CAP).map(func(unit): return unit.id)

# Units kept at round end when more than five are home: the five strongest.
static func round_keep(rules, seat: int) -> Array:
	return rules.strongest(rules.recovering(seat), rules.CAP).map(func(unit): return unit.id)

# Lineups worth trying for one side of the pending battle. The first entry is
# the plain lineup (strongest first, tokens on the lead).
static func lineups(rules, seat: int) -> Array:
	var units: Array = rules.strongest(rules.battle.armies[seat], rules.CAP)
	var player: Dictionary = rules.players[seat]
	var bonus: Dictionary = rules.battle_bonuses(seat)
	var tokens := {"arm": int(player.arm) + int(bonus.arm), "sh": int(player.sh) + int(bonus.sh)}
	var orders := [units]
	var reversed := units.duplicate()
	reversed.reverse()
	orders.append(reversed)
	for index in range(1, units.size()):
		var lead_first := units.duplicate()
		lead_first.push_front(lead_first.pop_at(index))
		orders.append(lead_first)
	if units.size() > 2:
		var anchor := units.duplicate()
		anchor.push_back(anchor.pop_front())
		orders.append(anchor)
	var result := []
	var seen := {}
	for order in orders:
		for placement in ["lead", "strongest", "none"]:
			if placement != "lead" and tokens.arm + tokens.sh == 0: continue
			var lineup := _lineup(rules, order, player, tokens, placement)
			var key := JSON.stringify(lineup)
			if seen.has(key): continue
			seen[key] = true
			result.append(lineup)
	return result

static func _lineup(rules, order: Array, player: Dictionary, tokens: Dictionary, placement: String) -> Array:
	var gear: Array = player.gear.duplicate()
	var result := []
	for unit in order:
		var entry := lineup_entry(unit, gear)
		result.append(entry)
	# Drifters from hand join at the back.
	for drifter in int(player.get("drifters", 0)): result.append({"name": "Drifter", "arm": 0, "sh": 0})
	if placement == "none" or result.is_empty(): return result
	var target := 0
	if placement == "strongest":
		var best := -1
		for index in order.size():
			var power: int = rules.strength(order[index])
			if power > best:
				best = power
				target = index
	# The Zweihander can't carry tokens; they go to the next unit instead.
	while target < result.size() and (result[target].get("gear", "") == "Zweihander" or result[target].get("extra", []).has("Zweihander")): target += 1
	if target < result.size():
		result[target].arm = tokens.arm
		result[target].sh = tokens.sh
	return result

# A unit's lineup entry: its own gear, else the next spare gear; Master
# Swordsman also takes up to two more spares.
static func lineup_entry(unit: Dictionary, spare: Array) -> Dictionary:
	var entry := {"name": unit.name, "map_id": unit.id, "arm": 0, "sh": 0}
	if not unit.gear.is_empty(): entry.gear = unit.gear
	elif not spare.is_empty(): entry.gear = spare.pop_front()
	var extra: Array = unit.get("extra", []).duplicate()
	if unit.name == "Master Swordsman":
		while extra.size() < 2 and not spare.is_empty(): extra.append(spare.pop_front())
	if not extra.is_empty(): entry.extra = extra
	return entry

# What a seat can know: the other side's face-down orders and hand are
# resampled from the public record, and every unrevealed supply deck is shuffled.
static func sample_hidden(rules, viewer: int, rng: RandomNumberGenerator):
	var copy = rules.clone()
	var other := 1 - viewer
	if copy.phase != "score":
		var unknown := START_ORDERS.duplicate()
		for action in copy.revealed_orders[other]: unknown[action] -= 1
		var hidden := []
		for location in copy.stacks.size():
			for token in copy.stacks[location]:
				if token.seat == other: hidden.append(token)
		var assignment := _assign(copy, other, hidden, unknown, rng)
		if assignment.size() != hidden.size(): assignment = hidden.map(func(token): return token.action)
		for index in hidden.size():
			hidden[index].action = assignment[index]
			unknown[assignment[index]] -= 1
		copy.players[other].orders = unknown
	for deck in copy.supplies:
		for index in range(deck.size() - 1, 0, -1):
			var swap := rng.randi_range(0, index)
			var name = deck[index]
			deck[index] = deck[swap]
			deck[swap] = name
	return copy

# A random action for each hidden token that its location allows, within the
# orders the seat could still have. Backtracks, so it always finds one when the
# real placement exists.
static func _assign(rules, seat: int, tokens: Array, pool: Dictionary, rng: RandomNumberGenerator) -> Array:
	if tokens.is_empty(): return []
	var token: Dictionary = tokens[0]
	var actions: Array = rules.ACTIONS.filter(func(action): return int(pool[action]) > 0 and rules.legal_order(seat, action, token.at))
	for index in range(actions.size() - 1, 0, -1):
		var swap := rng.randi_range(0, index)
		var held = actions[index]
		actions[index] = actions[swap]
		actions[swap] = held
	for action in actions:
		pool[action] -= 1
		var rest := _assign(rules, seat, tokens.slice(1), pool, rng)
		pool[action] += 1
		if rest.size() == tokens.size() - 1:
			rest.push_front(action)
			return rest
	return []
