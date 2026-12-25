extends RefCounted
## Isolated, player-relative simulation states. Never copy hidden draw order,
## rival order identities, rival unit identities, or the live RNG state.
const State = preload("res://map/game_state.gd")
const Config = preload("res://map/config.gd")
const Orders = preload("res://map/order_rules.gd")

static func _header(src: State, key: int) -> State:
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
	s.order = src.order.duplicate(true)
	s.produce_moves = src.produce_moves
	s.workshop_buys = src.workshop_buys
	s.pack_route = src.pack_route.duplicate(true)
	s.deployment = src.deployment.duplicate(true)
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

static func _offers(src: State, s: State) -> void:
	for key in ["draws","unit_buys","market_buys","fallback","workshop","fence_count","offer_source"]:
		s.market.set(key, src.market.get(key))
	for key in ["row","hand","fence_offers","pending_offers","gear_names"]:
		s.market.set(key, src.market.get(key).duplicate())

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
	return s

static func _remove(s: State, title: String) -> void:
	if not s.cards.has(title): return
	var spec: Dictionary = s.cards[title]
	if spec.kind == "unit" and int(spec.cost) in [1,2,3]:
		s.market.unit_decks[int(spec.cost)-1].erase(title)
	else:
		s.market.stock.erase(title)

static func sample(src: State, key: int) -> State:
	var s := _header(src, key)
	var me := s.active
	var rival := 1-me
	s.players[me] = src.players[me].duplicate(true)
	var other: Dictionary = s.players[rival]
	# Rival draft, hidden roster, and private leftovers are unknown. Generate
	# possible assignments without looking up the actual cards in those slots.
	other.orders = {"Shop":2,"Mobilize":2,"Produce":2}
	for key_name in ["water","arm","sh"]: other[key_name] = src.players[rival][key_name]
	for key_name in ["support","gear"]: other[key_name] = src.players[rival][key_name].duplicate()
	s.market.setup(s.cards, s.rng)
	s.market.stock.append_array(s.market.row)
	_offers(src,s)
	for name in s.market.row + s.market.hand + s.market.fence_offers + s.draft + other.support + other.gear:
		_remove(s,name)
	var player: Dictionary = s.players[me]
	for name in player.support + player.gear + player.discard: _remove(s,name)
	for unit in player.units + player.recover: _remove(s,unit.name)
	# Subtract visible deck sizes after known cards. The missing copies form
	# the pool of possible opposing units, discarded purchases and losses.
	var missing := []
	for tier in 3:
		var deck: Array = s.market.unit_decks[tier]
		while deck.size() > src.market.unit_decks[tier].size():
			missing.append(deck.pop_front())
	for zone in ["units","recover"]:
		for visible in src.players[rival][zone]:
			var title := "Drifter"
			if not missing.is_empty(): title = missing.pop_at(s.rng.randi_range(0,missing.size()-1))
			other[zone].append({"id":visible.id,"name":title,"at":visible.at,"gear":""})
	# Constrain high-restriction slots (bases and river) before flexible ones.
	for site in [Config.BASES[rival], 2, 0, 1, Config.BASES[me]]:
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
	return s
