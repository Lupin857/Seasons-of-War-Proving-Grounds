extends RefCounted
# The quick "imagined player" for Map vs. Rival. The rival's search uses it to
# play out possible futures for both seats; it never makes the rival's real
# choices. Fixed scores here only shape those imagined games.

const Moves = preload("res://map_moves.gd")
const Eval = preload("res://map_eval.gd")

# Smart mode (the default) makes shop and march choices by trying each option
# on a copy of the match and keeping whatever the win-chance estimate likes
# best. Plain mode is the original fixed-score player, kept as a baseline.
var smart := true

func _init(smart_mode: = true) -> void:
	smart = smart_mode

# Plays one step for whoever must act, both seats included.
func step(rules) -> void:
	match rules.phase:
		"formation":
			var state: Dictionary = rules.enter_battle([formation(rules, 0), formation(rules, 1)], true)
			rules.finish_battle(state.battle)
		"score":
			if rules.winner < 0: rules.next_round(Moves.round_keep(rules, 0))
		_: resolve(rules)

func plan(rules) -> void :
	var order := plan_order(rules)
	rules.place(order.action, order.at)

func plan_order(rules) -> Dictionary:
	var seat: int = rules.active
	var player: Dictionary = rules.players[seat]
	var remaining: Dictionary = player.orders
	var orders := []
	for stack in rules.stacks:
		for token in stack:
			if token.seat == seat: orders.append(token)
	var seen := orders.map( func(token): return token.action)
	var want := "Mobilize"
	if not "Shop" in seen and player.water >= 2: want = "Shop"
	elif not "Produce" in seen and (player.water < 3 or remaining.Mobilize == 0): want = "Produce"
	elif remaining.Mobilize == 0: want = "Shop" if remaining.Shop > 0 else "Produce"
	if remaining[want] <= 0:
		for action in rules.ACTIONS:
			if remaining[action] > 0:
				want = action
				break
	var location: int = rules.BASES[seat]
	var base_ready: bool = player.recover.size() >= 2 and not orders.any(func(token): return token.at == rules.BASES[seat] and token.action == "Mobilize")
	if want == "Mobilize" and not base_ready:
		var best := - INF
		for field in rules.fields.size():
			var power := total(rules, _marching_units(rules, seat, field))
			var enemy := total(rules, rules.at(1 - seat, field))
			var owner: int = rules.control(field)
			var value := power * 0.35 - enemy * 0.55 + float(rules.fields[field].vp)
			if owner == -1: value += 4
			if owner == seat: value -= 4
			if power == 0: value -= 12
			if orders.any( func(token): return token.at == field): value -= 4
			if rules.fields[field].name == "Pipe Spigot": value += 0.6
			if value > best:
				best = value
				location = field
	return {"action": want, "at": location}

func resolve(rules) -> void :
	match rules.phase:
		"draft": _draft(rules)
		"ready": rules.ready_units(Moves.ready_options(rules, rules.active).back())
		"dealer": _dealer(rules)
		"planning": plan(rules)
		"resolve": rules.reveal(reveal_at(rules))
		"shop": _smart_shop(rules) if smart else _shop(rules)
		"move": _smart_move(rules) if smart else _move(rules)
		"produce_move": rules.finish_order()

# Opening pick: the card that most raises the estimate (smart), else the strongest.
func _draft(rules) -> void:
	var seat: int = rules.active
	var best := 0
	var best_value := -INF
	for index in rules.draft.size():
		var value: float
		if smart:
			var copy = rules.clone()
			copy.draft_unit(index)
			value = Eval.value(copy, seat)
		else: value = float(rules.cards[rules.draft[index]].power)
		if value > best_value:
			best_value = value
			best = index
	rules.draft_unit(best)

# Scrap Dealer's gear: bought when it raises the estimate (smart) or with an army.
func _dealer(rules) -> void:
	var seat: int = rules.active
	if int(rules.cards[rules.dealer].cost) > int(rules.players[seat].water):
		rules.dealer_choice(false)
		return
	if smart:
		var copy = rules.clone()
		copy.dealer_choice(true)
		var skip = rules.clone()
		skip.dealer_choice(false)
		rules.dealer_choice(Eval.value(copy, seat) > Eval.value(skip, seat))
	else: rules.dealer_choice(rules.players[seat].units.size() >= 3)

func reveal_at(rules) -> int:
	var eligible: Array = rules.exposed(rules.active)
	for location in eligible:
		var token = rules.stacks[location].back()
		if token.action == "Shop" and rules.players[rules.active].water >= 2: return location
	return eligible[0]

func _shop(rules) -> void :
	var seat: int = rules.active
	var player: Dictionary = rules.players[seat]
	if rules.shop_tier == 0:
		if rules.round_number >= 2 and player.units.size() >= 3 and player.water >= rules.upgrade_cost() + 2:
			if rules.upgrade_shop(): return
		var tier := mini(int(player.unlocked_tier), maxi(1, int(player.water)))
		rules.choose_shop_tier(tier)
	var options: Array = rules.shop_offers()
	var picked := -1
	var replace_id := -1
	var best := - INF
	for index in options.size():
		var card: Dictionary = rules.cards[options[index]]
		if rules.shop_price(card.name) > player.water: continue
		var candidate_replace := -1
		var value := -1.0
		match card.kind:
			"unit":
				var roster: Array = rules.at(seat, rules.order.at)
				value = 2 + card.power * 1.1 - card.cost * 0.5
				if roster.size() >= rules.CAP:
					var weak: Dictionary = rules.strongest(roster).back()
					if card.power <= rules.strength(weak): continue
					candidate_replace = weak.id
					value -= rules.strength(weak)
			"support":
				if player.support.size() < rules.CAP:
					match card.name:
						"Moisture Harvester", "Wind Farm":
							if card.name not in player.support: value = 3.4 if rules.round_number <= 4 else 1.2
						"Infirmary Tent": value = 3.0 if player.units.size() >= 6 and card.name not in player.support else 0.0
						"Smithy", "Dowser's Bathhouse", "Training Yard", "Dowser's Blessing":
							value = 2.2 if player.units.size() >= 3 else 0.0
						"The Fence", "Mobile Workshop":
							if card.name not in player.support: value = 2.2
			"gear":
				if player.gear.is_empty() and player.units.size() >= 3: value = 2.5
		if value > best and value > 0:
			picked = index
			replace_id = candidate_replace
			best = value
	if picked < 0 or not rules.buy(picked, replace_id): rules.finish_order()

func _move(rules) -> void :
	var seat: int = rules.active
	var destination: int = rules.order.at
	var owner: int = rules.control(destination)
	var available := _marching_units(rules, seat, destination)
	var selected := available if owner == 1 - seat else available.slice(0, 2)
	if owner == 1 - seat and total(rules, selected) + 1 < total(rules, rules.at(1 - seat, destination)):
		rules.finish_order()
		return
	var keep: Array = rules.strongest(rules.at(seat, destination) + selected).map( func(u): return u.id)
	if not rules.move(selected.map( func(u): return u.id), keep): rules.finish_order()

func formation(rules, seat: int) -> Array:
	var units: Array = rules.strongest(rules.battle.armies[seat])
	var player: Dictionary = rules.players[seat]
	var bonus: Dictionary = rules.battle_bonuses(seat)
	var gear: Array = player.gear.duplicate()
	var result := []
	for unit in units:
		var entry := Moves.lineup_entry(unit, gear)
		if result.is_empty() and entry.get("gear", "") != "Zweihander" and not entry.get("extra", []).has("Zweihander"):
			entry.arm = player.arm + bonus.arm
			entry.sh = player.sh + bonus.sh
		result.append(entry)
	for drifter in int(player.get("drifters", 0)): result.append({"name": "Drifter", "arm": 0, "sh": 0})
	return result

func total(rules, units: Array) -> int:
	var value := 0
	for unit in units: value += rules.strength(unit)
	return value

func _marching_units(rules, seat: int, destination: int) -> Array:
	var origins: Array = rules.origins(seat, destination)
	var mobile := origins.filter( func(unit): return unit.at >= 3)
	for location in rules.fields.size():
		var stationed: Array = origins.filter( func(unit): return unit.at == location)
		var count := stationed.size()
		if count > 1: mobile.append_array(rules.strongest(stationed, count - 1))
	return rules.strongest(mobile)

func _choose_tier(rules) -> bool:
	var player: Dictionary = rules.players[rules.active]
	if rules.round_number >= 2 and player.units.size() >= 3 and player.water >= rules.upgrade_cost() + 2:
		if rules.upgrade_shop(): return true
	# The Support row is offered in every Shop, so any unit tier will do.
	rules.choose_shop_tier(mini(int(player.unlocked_tier), maxi(1, int(player.water))))
	return false

# One purchase per call: the card that most raises the estimate, or none.
func _smart_shop(rules) -> void:
	if rules.shop_tier == 0 and _choose_tier(rules): return
	var seat: int = rules.active
	var best_value := Eval.value(rules, seat)
	var best := {}
	for move in Moves.legal(rules):
		if move.kind != "buy": continue
		var copy = rules.clone()
		Moves.apply(copy, move)
		var value := Eval.value(copy, seat)
		if value > best_value:
			best_value = value
			best = move
	if best.is_empty() or not Moves.apply(rules, best): rules.finish_order()

# The march (or staying put) that leaves the best estimate, with any battle
# fought out quickly using plain lineups.
func _smart_move(rules) -> void:
	var seat: int = rules.active
	var best := {"kind": "finish"}
	var stay = rules.clone()
	stay.finish_order()
	var best_value := Eval.value(stay, seat)
	for move in Moves.legal(rules):
		if move.kind != "march": continue
		var copy = rules.clone()
		if not Moves.apply(copy, move): continue
		if copy.phase == "formation":
			var state: Dictionary = copy.enter_battle([formation(copy, 0), formation(copy, 1)], true)
			copy.finish_battle(state.battle)
		var value := Eval.value(copy, seat)
		if value > best_value:
			best_value = value
			best = move
	if not Moves.apply(rules, best): rules.finish_order()
