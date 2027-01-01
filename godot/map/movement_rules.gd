extends RefCounted

const Orders = preload("res://map/order_rules.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")
const Memory = preload("res://map/battle_memory.gd")

static func adjacent(origin: int, destination: int) -> bool:
	if origin in Config.BASES: return destination in Config.BASE_NEIGHBORS
	if destination in Config.BASES: return origin in Config.BASE_NEIGHBORS
	return absi(origin - destination) == 1

static func origins(state: State, seat: int, destination: int) -> Array:
	var found := []
	if state.order.has("pack_origin"):
		for unit in state.players[seat].units:
			if unit.at == state.order.pack_origin: found.append(unit)
	elif destination >= 0 and destination < state.board.fields.size():
		for unit in state.players[seat].units:
			if adjacent(unit.at, destination): found.append(unit)
	return found

# Preview and resolution must agree on the pack limit, origin and unique IDs.
static func _staged_army(state: State, seat: int, destination: int, ids: Array) -> Array:
	if state.phase != "move" or seat != state.active or destination != state.order.at: return []
	if ids.is_empty() or ids.size() > state.order.get("pack_limit", Config.CAP): return []
	var army := origins(state, seat, destination).filter(func(unit): return unit.id in ids)
	return army if army.size() == ids.size() else []

static func can_stage_move(state: State, seat: int, destination: int, ids: Array) -> bool:
	return not _staged_army(state, seat, destination, ids).is_empty()

static func move(state: State, ids: Array, keep: Array = []) -> bool:
	var army := _staged_army(state, state.active, state.order.get("at", -1), ids)
	if army.is_empty(): return false
	var enemy := state.board.at(1 - state.active, state.order.at)
	if not enemy.is_empty():
		state.battle = {"at": state.order.at, "attacker": state.active, "armies": [[], []], "bonuses":[], "attack_size":army.size()}
		state.battle.armies[state.active] = army
		state.battle.armies[1 - state.active] = enemy
		preload("res://map/combat_rules.gd").prepare_armies(state)
		state.phase = "formation"
		return true
	var combined := state.board.at(state.active, state.order.at) + army
	var visible := []
	var token_places := []
	if not state.sightings[state.active].is_empty():
		for unit in army:
			if unit.name != "Drifter" and unit.at not in visible: visible.append(unit.at)
			if unit.name == "Drifter" and unit.at not in token_places: token_places.append(unit.at)
		if not visible.is_empty(): visible.append(state.order.at)
		if not token_places.is_empty(): token_places.append(state.order.at)
	if combined.size() > Config.CAP:
		if keep.size() != Config.CAP or combined.filter(func(unit): return unit.id in keep).size() != Config.CAP: return false
		for unit in combined:
			if unit.id not in keep:
				if unit.name == "Drifter": Memory.forget(state,state.active,[unit.at],true)
				if unit.name != "Drifter" and Memory.RECOVERY not in visible:
					visible.append(Memory.RECOVERY)
					if state.order.at not in visible: visible.append(state.order.at)
				state.board.remove_unit(state.active, unit, State.Board.Removal.OVERFLOW)
		combined = combined.filter(func(unit): return unit.id in keep)
	for unit in combined: unit.at = state.order.at
	if not visible.is_empty(): Memory.move(state,state.active,visible)
	if not token_places.is_empty(): Memory.move(state,state.active,token_places,true)
	state.note = "%s moved to %s." % [Config.SEATS[state.active], state.board.location_name(state.order.at)]
	Orders.finish_order(state)
	return true

static func can_produce_shift(state: State, unit_id: int, destination: int) -> bool:
	if state.phase != "produce_move" or destination < 0 or destination >= state.board.stacks.size(): return false
	if state.produce_moves <= 0 or destination == Config.BASES[1-state.active]: return false
	if state.board.at(state.active, destination).size() >= Config.CAP: return false
	for unit in state.players[state.active].units:
		if unit.id != unit_id or unit.at == destination: continue
		if not adjacent(unit.at, destination): return false
		if state.pack_route.is_empty(): return true
		return state.pack_route.from == unit.at and state.pack_route.to == destination
	return false

static func produce_shift(state: State, unit_id: int, destination: int) -> bool:
	if not can_produce_shift(state, unit_id, destination): return false
	for unit in state.players[state.active].units:
		if unit.id != unit_id: continue
		if state.board.control(destination) == 1-state.active:
			state.order.pack_home = state.order.at
			state.order.at = destination
			state.order.pack_origin = unit.at
			state.order.pack_limit = 1 if not state.pack_route.is_empty() else 2
			state.phase = "move"
			return true
		state.pack_route = {"from":unit.at, "to":destination}
		unit.at = destination
		Memory.move(state,state.active,[state.pack_route.from,destination],unit.name == "Drifter")
		state.produce_moves -= 1
		if state.produce_moves % 2 == 0: state.pack_route.clear()
		if state.produce_moves == 0: Orders.finish_order(state)
		return true
	return false
