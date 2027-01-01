extends RefCounted

const Equipment = preload("res://map/equipment.gd")

# Hard search seeds a separate continuation stream per actor and world.
# Re-seeding at each root alternative pairs the draws without touching game
# RNG or allowing a rival's private action count to advance our stream.
var _streams: Array[RandomNumberGenerator] = []
var _route_world := 0
var _route_round := -1
var _routes := [null,null]
var _owners := []

func _clear_routes() -> void:
	_route_world = 0
	_route_round = -1
	_routes[0] = null
	_routes[1] = null
	_owners.clear()

func begin_rollout(seed_value: int) -> void:
	_clear_routes()
	if _streams.is_empty():
		_streams.append(RandomNumberGenerator.new())
		_streams.append(RandomNumberGenerator.new())
	for seat in 2:
		_streams[seat].seed = hash([seed_value, seat])

func draft_pick(rules) -> int:
	return _streams[rules.state.active].randi_range(0, rules.state.draft.size()-1)

# Sample from the actor's paired rollout stream, never the match RNG.
func rollout_index(seat: int, count: int) -> int:
	if seat < 0 or seat >= _streams.size() or count < 1: return -1
	return 0 if count == 1 else _streams[seat].randi_range(0,count-1)

# A rollout may resolve the sampled defenders, but neither player gets to
# inspect them before deciding to attack. Count visible backs at a fixed prior.
func _defense_estimate(rules, seat: int, field: int) -> int:
	return 2 * rules.at(1 - seat, field).size()

# Only for projecting later rounds inside a rollout. Keep the same cheap
# continuation for both branches. Real starter decisions go through Search.
func projected_starter(rules) -> int:
	var chooser: int = rules.first_chooser()
	if chooser < 0: return -1
	if not _streams.is_empty(): return _streams[chooser].randi_range(0,1)
	for site in rules.state.board.fields.size():
		if rules.control(site) == -1: return chooser
	return 1 - chooser

func plan(rules) -> void :
	var order := plan_order(rules)
	rules.place_order(rules.state.active, order.action, order.at)
	if _route_round >= 0 and rules.state.phase != "planning": _clear_routes()

func plan_order(rules) -> Dictionary:
	var seat: int = rules.state.active
	var player: Dictionary = rules.state.players[seat]
	var remaining: Dictionary = player.orders
	if not _streams.is_empty(): return _sample_order(rules,seat,remaining)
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
			var power := total(rules, _marching_units(rules, rules.origins(seat, field)))
			var enemy := _defense_estimate(rules, seat, field)
			var owner: int = rules.control(field)
			var value := power * 0.35 - enemy * 0.55 + float(rules.state.board.fields[field].vp)
			if owner == -1: value += 4
			if owner == seat: value -= 4
			if power == 0: value -= 12
			if orders.any( func(token): return token.at == field): value -= 4
			if rules.state.board.fields[field].name in ["Pipe Spigot", "Hidden Reservoir"]: value += 0.6
			if value > best:
				best = value
				location = field
	return {"action": want, "at": location}

# Placing a hidden order only changes the stack, actor and remaining orders.
# Cache routes during that phase, never the actor's choice or order counts.
func _planning_routes(rules, seat: int) -> Dictionary:
	var state = rules.state
	var world: int = state.get_instance_id()
	if _route_world != world or _route_round != state.round_number:
		_clear_routes()
		_route_world = world
		_route_round = state.round_number
		for site in state.board.fields.size(): _owners.append(rules.control(site))
	if _routes[seat] != null: return _routes[seat]
	var fields := []
	var shops := [rules.BASES[seat],rules.BASES[seat]]
	for site in _owners.size():
		var owner: int = _owners[site]
		if rules.Orders.legal_order(state,seat,"Shop",site):
			shops.append(site)
			if owner == seat: shops.append(site)
		if not rules.origins(seat,site).is_empty():
			fields.append(site)
			if owner != seat: fields.append(site)
	_routes[seat] = {"fields":fields,"shops":shops}
	return _routes[seat]

# Continuation sampling only. Keep useful destinations in play without
# assigning fixed bonuses to individual sites or reading opposing orders.
func _sample_order(rules, seat: int, remaining: Dictionary) -> Dictionary:
	var rng := _streams[seat]
	var choices := []
	var routes := _planning_routes(rules,seat)
	var fields: Array = routes.fields
	var shops: Array = routes.shops
	var base: int = rules.BASES[seat]
	var sites: int = rules.state.board.fields.size()
	if remaining.Mobilize > 0 and not fields.is_empty(): choices.append("Mobilize")
	if remaining.Shop > 0 and rules.state.players[seat].water > 0: choices.append("Shop")
	if remaining.Produce > 0: choices.append("Produce")
	if choices.is_empty():
		for action in rules.ACTIONS:
			if remaining[action] > 0: choices.append(action)
	var want: String = choices[rng.randi_range(0,choices.size()-1)]
	match want:
		"Mobilize":
			base = rng.randi_range(0,sites-1) if fields.is_empty() else fields[rng.randi_range(0,fields.size()-1)]
		"Shop": base = shops[rng.randi_range(0,shops.size()-1)]
		"Produce":
			var target := rng.randi_range(0,sites)
			if target < sites: base = target
	return {"action":want, "at":base}

func resolve(rules) -> void :
	# Search may commit the final order itself between policy calls.
	if _route_round >= 0 and rules.state.phase != "planning": _clear_routes()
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
	if not _streams.is_empty(): return eligible[_streams[rules.state.active].randi_range(0,eligible.size()-1)]
	for location in eligible:
		var token = rules.state.board.stacks[location].back()
		if token.action == "Shop" and rules.state.players[rules.state.active].water >= 2: return location
	return eligible[0]

func _shop(rules) -> void :
	var seat: int = rules.state.active
	var player: Dictionary = rules.state.players[seat]
	if not rules.state.deployment.is_empty():
		var sites: Array = rules.state.deployment.options
		var slot := 0 if _streams.is_empty() else _streams[seat].randi_range(0,sites.size()-1)
		rules.deploy_pipewalker(sites[slot])
		return
	var market = rules.state.market
	if not market.ready():
		var preferred: int
		if not _streams.is_empty():
			preferred = _streams[seat].randi_range(1,clampi(player.water,1,3))
		else:
			# Pick a complementary price after seeing the first pair.
			var budget := int(player.water)
			if market.hand.is_empty() and budget == 3: budget = 2
			elif not market.hand.is_empty():
				budget -= int(rules.state.cards[market.hand.front()].cost)
			preferred = clampi(budget, 1, 3)
		for cost in [preferred, 1, 2, 3]:
			if rules.draw_units(seat, cost): return
	var options: Array = rules.shop_offers()
	var picked := -1
	var replace_id := -1
	var best := - INF
	# No purchase occurs during the scan. Reuse the original roster order
	# but sample the replacement separately for each affordable unit.
	var roster := []
	var roster_ready := false
	for index in options.size():
		if not rules.can_start_purchase(seat, index): continue
		var card: Dictionary = rules.state.cards[options[index]]
		if card.kind == "unit" and not roster_ready:
			roster = rules.at(seat,rules.state.order.at)
			roster_ready = true
		var candidate_replace := -1
		var value := -1.0
		if not _streams.is_empty():
			# Sample affordable options, including gear and support.
			# No per-title valuation or forecasts here.
			var rng := _streams[seat]
			if card.kind == "unit":
				if roster.size() >= rules.CAP: candidate_replace = roster[rng.randi_range(0,roster.size()-1)].id
			elif card.kind == "support" and player.support.size() >= rules.CAP:
				candidate_replace = rng.randi_range(0,player.support.size()-1)
			value = 1.0 + rng.randf()
		else:
			match card.kind:
				"unit":
					value = 2 + card.power * 1.1 - rules.shop_price(card.name) * 0.5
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
					if rules.shop_price(card.name) == 0 or (player.gear.is_empty() and player.units.size() >= 3): value = 2.5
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
	var origins: Array = rules.origins(seat, destination)
	var available := _marching_units(rules, origins)
	var limit := mini(rules.CAP, rules.state.order.get("pack_limit", rules.CAP))
	var count := limit if owner == 1 - seat else mini(limit, 2)
	if not _streams.is_empty():
		var rng := _streams[seat]
		if available.is_empty() or rng.randi_range(0,3) == 0:
			available = rules.strongest(origins)
		if not available.is_empty():
			count = mini(limit,available.size())
			if owner != 1-seat: count = rng.randi_range(1,count)
	var selected := available if count >= available.size() else available.slice(0,count)
	if _streams.is_empty() and owner == 1 - seat and total(rules, selected) + 1 < _defense_estimate(rules, seat, destination):
		rules.finish_order()
		return
	# Movement only consults keep for overflow at a friendly destination.
	var keep := []
	if owner == seat:
		var stationed: Array = rules.at(seat, destination)
		if stationed.size() + selected.size() > rules.CAP:
			for unit in rules.strongest(stationed + selected): keep.append(unit.id)
	var ids := []
	for unit in selected: ids.append(unit.id)
	if not rules.move(ids, keep): rules.finish_order()

func formation(rules, seat: int) -> Array:
	var units: Array = rules.strongest(rules.state.battle.armies[seat])
	var player: Dictionary = rules.state.players[seat]
	var bonus: Dictionary = rules.battle_bonuses(seat)
	var gear: Array = player.gear.duplicate()
	var result := []
	var assigned_tokens := false
	for unit in units:
		var entry := {"name": unit.name, "map_id": unit.id, "arm": 0, "sh": 0}
		var items := Equipment.items(unit)
		while not gear.is_empty() and items.size() < Equipment.capacity(unit):
			items.append(gear.pop_front())
		if not items.is_empty(): Equipment.assign(entry, items)
		if not assigned_tokens and "Zweihander" not in items:
			entry.arm = player.arm + bonus.arm
			entry.sh = player.sh + bonus.sh
			assigned_tokens = true
		result.append(entry)
	return result

func total(rules, units: Array) -> int:
	var value := 0
	for unit in units: value += rules.strength(unit)
	return value

func _marching_units(rules, origins: Array) -> Array:
	# Keep base units first, then each field in board order. Tied strength
	# must see the same input ordering as separate per-field filters.
	var mobile := []
	var fields := []
	fields.resize(rules.state.board.fields.size())
	for unit in origins:
		if unit.at >= 3:
			mobile.append(unit)
		elif unit.at >= 0 and unit.at < fields.size():
			if fields[unit.at] == null: fields[unit.at] = []
			fields[unit.at].append(unit)
	for stationed in fields:
		if stationed == null: continue
		var count: int = stationed.size()
		if count > 1: mobile.append_array(rules.strongest(stationed, count - 1))
	return rules.strongest(mobile)
