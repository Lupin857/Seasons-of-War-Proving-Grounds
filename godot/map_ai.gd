extends RefCounted

func plan(rules) -> void :
	var order := plan_order(rules)
	rules.place_order(rules.state.active, order.action, order.at)

func plan_order(rules) -> Dictionary:
	var seat: int = rules.state.active
	var player: Dictionary = rules.state.players[seat]
	var remaining: Dictionary = player.orders
	var orders := []
	for stack in rules.state.board.stacks:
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
	if want == "Mobilize":
		var best := - INF
		for field in rules.state.board.fields.size():
			var power := total(rules, _marching_units(rules, seat, field))
			var enemy := total(rules, rules.at(1 - seat, field))
			var owner: int = rules.control(field)
			var value := power * 0.35 - enemy * 0.55 + float(rules.state.board.fields[field].vp)
			if owner == -1: value += 4
			if owner == seat: value -= 4
			if power == 0: value -= 12
			if orders.any( func(token): return token.at == field): value -= 4
			if field == 0: value += 0.6
			if value > best:
				best = value
				location = field
	return {"action": want, "at": location}

func resolve(rules) -> void :
	match rules.state.phase:
		"planning": plan(rules)
		"resolve": rules.reveal(reveal_at(rules))
		"shop": _shop(rules)
		"move": _move(rules)
		"produce_move":
			var seat: int = rules.state.active
			for field in rules.state.board.fields.size():
				if rules.control(field) != -1: continue
				for unit in rules.strongest(rules.at(seat, rules.BASES[seat])):
					if rules.produce_shift(unit.id, field): return
			rules.finish_order()

func reveal_at(rules) -> int:
	var eligible: Array = rules.exposed(rules.state.active)
	for location in eligible:
		var token = rules.state.board.stacks[location].back()
		if token.action == "Shop" and rules.state.players[rules.state.active].water >= 2: return location
	return eligible[0]

func _shop(rules) -> void :
	var seat: int = rules.state.active
	var player: Dictionary = rules.state.players[seat]
	if not rules.state.deployment.is_empty():
		rules.deploy_pipewalker(rules.state.deployment.options[0])
		return
	var market = rules.state.market
	if not market.ready():
		# Pick a complementary price after seeing the first pair.
		var budget := int(player.water)
		if market.hand.is_empty() and budget == 3: budget = 2
		elif not market.hand.is_empty():
			budget -= int(rules.state.cards[market.hand.front()].cost)
		var preferred := clampi(budget, 1, 3)
		for cost in [preferred, 1, 2, 3]:
			if rules.draw_units(seat, cost): return
	var options: Array = rules.shop_offers()
	var picked := -1
	var replace_id := -1
	var best := - INF
	for index in options.size():
		var card: Dictionary = rules.state.cards[options[index]]
		if not rules.can_start_purchase(seat, index): continue
		var candidate_replace := -1
		var value := -1.0
		match card.kind:
			"unit":
				var roster: Array = rules.at(seat, rules.state.order.at)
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
							if card.name not in player.support: value = 3.4 if rules.state.round_number <= 4 else 1.2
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
	if picked >= 0 and rules.buy(picked, replace_id): return
	if not rules.skip_fence(): rules.finish_order()

func _move(rules) -> void :
	var seat: int = rules.state.active
	var destination: int = rules.state.order.at
	var owner: int = rules.control(destination)
	var available := _marching_units(rules, seat, destination)
	var selected := available if owner == 1 - seat else available.slice(0, 2)
	if owner == 1 - seat and total(rules, selected) + 1 < total(rules, rules.at(1 - seat, destination)):
		rules.finish_order()
		return
	var keep: Array = rules.strongest(rules.at(seat, destination) + selected).map( func(u): return u.id)
	if not rules.move(selected.map( func(u): return u.id), keep): rules.finish_order()

func formation(rules, seat: int) -> Array:
	var units: Array = rules.strongest(rules.state.battle.armies[seat])
	var player: Dictionary = rules.state.players[seat]
	var bonus: Dictionary = rules.battle_bonuses(seat)
	var gear: Array = player.gear.duplicate()
	var result := []
	for unit in units:
		var entry := {"name": unit.name, "map_id": unit.id, "arm": 0, "sh": 0}
		if not unit.gear.is_empty(): entry.gear = unit.gear; entry.extra_gear = unit.get("extra_gear", [])
		elif not gear.is_empty(): entry.gear = gear.pop_front()
		if result.is_empty() and "Zweihander" not in preload("res://map/equipment.gd").items(entry):
			entry.arm = player.arm + bonus.arm
			entry.sh = player.sh + bonus.sh
		result.append(entry)
	return result

func total(rules, units: Array) -> int:
	var value := 0
	for unit in units: value += rules.strength(unit)
	return value

func _marching_units(rules, seat: int, destination: int) -> Array:
	var origins: Array = rules.origins(seat, destination)
	var mobile := origins.filter( func(unit): return unit.at >= 3)
	for location in rules.state.board.fields.size():
		var stationed: Array = origins.filter( func(unit): return unit.at == location)
		var count := stationed.size()
		if count > 1: mobile.append_array(rules.strongest(stationed, count - 1))
	return rules.strongest(mobile)
