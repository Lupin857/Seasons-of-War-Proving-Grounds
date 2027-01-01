extends RefCounted

const Rounds = preload("res://map/round_rules.gd")
const Effects = preload("res://map/card_effects.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")

static func legal_order(state: State, seat: int, action: String, location: int) -> bool:
	if action not in Config.ACTIONS or location < 0 or location >= state.board.stacks.size(): return false
	if action == "Produce": return location < state.board.fields.size() or location == Config.BASES[seat]
	if action == "Shop": return location == Config.BASES[seat] or state.board.can_deploy(location)
	return location < state.board.fields.size()

static func can_place_order(state: State, seat: int, action: String, location: int) -> bool:
	if state.phase != "planning" or seat != state.active: return false
	if not legal_order(state, seat, action, location): return false
	return state.players[seat].orders[action] > 0

static func place_order(state: State, seat: int, action: String, location: int) -> bool:
	if not can_place_order(state, seat, action, location): return false
	var order_pool: Dictionary = state.players[seat].orders
	order_pool[action] -= 1
	state.board.stacks[location].append({"seat": state.active, "action": action, "at": location})
	state.active = 1 - state.active
	var placed := 0
	for stack in state.board.stacks: placed += stack.size()
	if placed == 2 * Config.ORDERS_PER_ROUND:
		state.phase = "resolve"
		state.active = state.first
		_skip_blocked(state)
	return true

static func exposed(state: State, seat: int) -> Array:
	var result := []
	if seat < 0: return result
	for location in state.board.stacks.size():
		if _exposed_seat(state.board.stacks[location]) == seat:
			result.append(location)
	return result

static func _exposed_seat(stack: Array) -> int:
	return -1 if stack.is_empty() else stack.back().seat

static func _skip_blocked(state: State) -> void:
	var opponent_exposed := false
	for stack in state.board.stacks:
		var seat := _exposed_seat(stack)
		if seat == state.active: return
		if seat == 1 - state.active: opponent_exposed = true
	state.active = 1 - state.active
	if not opponent_exposed: Rounds.score_round(state)

static func reveal(state: State, location: int) -> bool:
	if state.phase != "resolve" or state.active < 0 or location < 0 or location >= state.board.stacks.size(): return false
	if _exposed_seat(state.board.stacks[location]) != state.active: return false
	state.order = state.board.stacks[location].pop_back()
	# Only turning over a token spends its public copy. Follow-up effects
	# can change the current action without revealing another token.
	state.unrevealed_orders[state.active][state.order.action] -= 1
	match state.order.action:
		"Produce":
			var water := Effects.new(state, state.active, "PRODUCE").produce()
			state.note = "%s produced %d water." % [Config.SEATS[state.active], water]
			if state.workshop_buys > 0:
				state.market.open_workshop(state.workshop_buys)
				state.phase = "shop"
			elif state.produce_moves > 0: state.phase = "produce_move"
			else: finish_order(state)
		"Shop":
			var lost := location < 3 and state.board.control(location) != state.active
			if lost: state.order.at = Config.BASES[state.active]
			state.market.open(lost, state.players[state.active].support.count("The Fence"))
			state.phase = "shop"
			state.note = "Forward Shop lost. One buy at base." if lost else ""
		"Mobilize":
			state.note = ""
			state.phase = "move"
	return true

static func finish_order(state: State) -> void:
	if state.order.has("pack_home") and state.produce_moves > 2:
		state.produce_moves -= 2
		state.order = {"action":"Produce", "seat":state.active, "at":state.order.pack_home}
		state.pack_route.clear()
		state.phase = "produce_move"
		return
	if state.phase == "shop":
		state.deployment.clear()
		state.market.close(state.cards)
		if state.produce_moves > 0:
			state.phase = "produce_move"
			return
	state.workshop_buys = 0
	state.produce_moves = 0
	state.phase = "resolve"
	state.order = {}
	state.active = 1 - state.active
	_skip_blocked(state)
