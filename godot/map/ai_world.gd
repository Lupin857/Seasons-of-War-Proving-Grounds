extends RefCounted
## Isolated, player-relative simulation states. Never copy hidden draw order,
## rival order identities, rival unit identities, or the live RNG state.
const State = preload("res://map/game_state.gd")
const Config = preload("res://map/config.gd")
const Orders = preload("res://map/order_rules.gd")
const Memory = preload("res://map/battle_memory.gd")
const Combat = preload("res://map/combat_rules.gd")
const Gear = preload("res://map/equipment.gd")

static func _header(src: State, key: int, private_visible := true) -> State:
	var s := State.new(src.target, key)
	# Immutable catalog data only.
	s.cards = src.cards
	s.combat = src.combat
	s.order_art = src.order_art
	s.board.fields = src.board.fields.duplicate(true)
	s.board.next_id = src.board.next_id
	s.active = src.active
	s.phase = src.phase
	s.first = src.first
	s.round_number = src.round_number
	s.scores = src.scores.duplicate()
	s.sightings = src.sightings.duplicate(true)
	s.seen_gear = src.seen_gear.duplicate(true)
	s.order = src.order.duplicate(true)
	s.unrevealed_orders = src.unrevealed_orders.duplicate(true)
	s.produce_moves = src.produce_moves
	s.workshop_buys = src.workshop_buys
	s.pack_route = src.pack_route.duplicate(true)
	if private_visible: s.deployment = src.deployment.duplicate(true)
	s.draft = src.draft.duplicate()
	if not s.deployment.is_empty():
		for unit in src.players[src.active].units:
			if unit.id == s.deployment.unit.id:
				# Fix the reference after installing the new roster.
				s.deployment.unit = unit.id
				break
	return s

static func _link(s: State) -> void:
	if not s.deployment.is_empty():
		for unit in s.players[s.active].units:
			if unit.id == s.deployment.unit:
				s.deployment.unit = unit
				break

static func _offers(src: State, s: State, private_visible := true) -> void:
	for key in ["draws","unit_buys","market_buys","fallback","workshop","fence_count","offer_source"]:
		if not private_visible and key == "offer_source": continue
		s.market.set(key, src.market.get(key))
	for key in ["row","hand","fence_offers","pending_offers","gear_names"]:
		if not private_visible and key in ["hand","fence_offers","pending_offers"]: continue
		s.market.set(key, src.market.get(key).duplicate())

static func _formation(src: State, s: State) -> void:
	if src.phase != "formation": return
	# The gather shows the cards that moved. IDs link those visible slots to
	# the cloned board only. No faces, bonuses or draft choices cross over.
	s.battle = {"at":src.battle.at,"attacker":src.battle.attacker,
		"armies":[[],[]],"bonuses":[]}
	for seat in 2:
		for back in src.battle.armies[seat]:
			if back.id < 0: continue # Combat adds temporary summons once.
			for unit in s.players[seat].units:
				if unit.id == back.id:
					s.battle.armies[seat].append(unit)
					break
	s.battle.attack_size = s.battle.armies[s.battle.attacker].size()
	Combat.prepare_armies(s)

static func fork(src: State) -> State:
	# Only call with a previously sampled state.
	var s := _header(src, src.rng.seed)
	s.rng.state = src.rng.state
	for seat in 2: s.players[seat] = src.players[seat].duplicate(true)
	s.board.stacks = src.board.stacks.duplicate(true)
	_offers(src, s)
	s.market.unit_decks = src.market.unit_decks.duplicate(true)
	s.market.stock = src.market.stock.duplicate()
	_link(s)
	_formation(src,s)
	return s

static func _unknown_supply(s: State, rival: int, observed: Dictionary) -> Dictionary:
	# Removing the first matching copy *after* shuffling pushes remaining
	# duplicates towards the bottom. Reduce counts before Market.setup instead.
	var player: Dictionary = s.players[1 - rival]
	var known := s.market.row + s.draft
	if s.active != rival:
		known.append_array(s.market.hand)
		known.append_array(s.market.fence_offers)
	known.append_array(s.players[rival].support)
	known.append_array(s.seen_gear[rival])
	known.append_array(player.support)
	known.append_array(player.gear)
	known.append_array(player.discard)
	for face in observed.values():
		known.append(face.name)
		known.append_array(face.items)
	for unit in player.units + player.recover:
		known.append(unit.name)
		known.append_array(Gear.items(unit))
	var supply := s.cards.duplicate()
	for title in known:
		if not supply.has(title): continue
		var spec: Dictionary = supply[title]
		if spec.copies > 0:
			supply[title] = spec.merged({"copies":int(spec.copies) - 1}, true)
	return supply

static func sample(src: State, key: int, viewer: int = -1) -> State:
	# At scoring the last active player need not be the initiative chooser.
	var me := viewer if viewer >= 0 else src.active
	var s := _header(src, key, me == src.active)
	if src.phase == "score": s.active = me
	var rival := 1-me
	s.players[me] = src.players[me].duplicate(true)
	var other: Dictionary = s.players[rival]
	# Rival draft, hidden roster, and private leftovers are unknown. Generate
	# possible assignments without looking up the actual cards in those slots.
	other.orders = s.unrevealed_orders[rival].duplicate()
	for key_name in ["water","arm","sh"]: other[key_name] = src.players[rival][key_name]
	other.support = src.players[rival].support.duplicate()
	# Setup deals a temporary row. Return it to the shuffled pool and
	# restore the real public row and the complete catalog of gear types.
	var observed := Memory.deal(src.players[rival], s.sightings[rival], s.rng)
	s.market.setup(_unknown_supply(src, rival, observed), s.rng)
	s.market.stock.append_array(s.market.row)
	_offers(src,s,src.active == me)
	# Reserve public purchases once, then sample only the unknown backs.
	other.gear = s.seen_gear[rival].duplicate()
	for i in maxi(0, src.players[rival].gear.size() - other.gear.size()):
		var slot := s.market.stock.find_custom(func(name): return name in s.market.gear_names)
		if slot < 0: break
		other.gear.append(s.market.stock.pop_at(slot))
	# Subtract visible deck sizes after known cards. The missing copies form
	# the pool of possible opposing units, discarded purchases and losses.
	var missing := []
	for tier in 3:
		var deck: Array = s.market.unit_decks[tier]
		while deck.size() > src.market.unit_decks[tier].size():
			missing.append(deck.pop_front())
	for zone in ["units","recover"]:
		for visible in src.players[rival][zone]:
			var unit := {"id":visible.id,"name":"Drifter","at":visible.at,"gear":""}
			if observed.has(visible.id):
				var face: Dictionary = observed[visible.id]
				unit.name = face.name
				Gear.assign(unit, face.items)
			elif visible.name != "Drifter" and not missing.is_empty():
				# Drifter has a distinct reverse in both table and formation views.
				unit.name = missing.pop_at(s.rng.randi_range(0,missing.size()-1))
			other[zone].append(unit)
	# Keep unassigned copies out of circulation on subsequent samples.
	other.discard.append_array(missing)
	# Constrain high-restriction slots (bases and river) before flexible ones.
	# Each restricted site admits four copies. With four orders per seat,
	# at most three have been revealed or assigned before the final pick.
	# Revisit this greedy assignment if pool sizes or site rules change.
	var sites := [Config.BASES[rival]]
	for site in s.board.fields.size():
		if not Orders.legal_order(s,rival,"Shop",site): sites.append(site)
	for site in s.board.fields.size():
		if site not in sites: sites.append(site)
	sites.append(Config.BASES[me])
	for site in sites:
		for token in src.board.stacks[site]:
			if token.seat == me:
				s.board.stacks[site].append(token.duplicate())
				continue
			var options := []
			for action in Config.ACTIONS:
				if other.orders[action] > 0 and Orders.legal_order(s,rival,action,site): options.append(action)
			var pick: String = options[s.rng.randi_range(0,options.size()-1)]
			other.orders[pick] -= 1
			s.board.stacks[site].append({"seat":rival,"action":pick,"at":site})
	_link(s)
	_formation(src,s)
	return s
