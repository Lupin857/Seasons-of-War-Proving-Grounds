extends RefCounted
const Memory = preload("res://map/battle_memory.gd")

const Catalog = preload("res://map/catalog.gd")
const Player = preload("res://map/player_state.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")

static func score_round(state: State) -> void:
	state.market.rotate()
	state.round_points.clear()
	for location in state.board.fields.size():
		var seat := state.board.control(location)
		var points := int(state.board.fields[location].vp) if seat >= 0 else 0
		state.round_points.append({"at": location, "seat": seat, "points": points})
		if seat >= 0:
			state.scores[seat] += points
			if state.board.fields[location].name == "Hidden Reservoir": Player.gain_water(state.players[seat], 1)
	if state.scores[0] != state.scores[1] and maxi(state.scores[0], state.scores[1]) >= state.target:
		state.winner = 0 if state.scores[0] > state.scores[1] else 1
	state.phase = "score"

static func recovering(state: State, seat: int) -> Array:
	return state.board.at(seat, Config.BASES[seat]) + state.players[seat].recover

static func first_chooser(state: State) -> int:
	if state.phase != "score" or state.winner >= 0 or state.scores[0] == state.scores[1]: return -1
	return 0 if state.scores[0] < state.scores[1] else 1

static func automatic_starter(state: State) -> int:
	if state.phase != "score" or state.winner >= 0 or state.scores[0] != state.scores[1]: return -1
	return 1 - state.first

static func next_round(state: State, keep: Array = [], chooser: int = -1, starter: int = -1) -> bool:
	if state.phase != "score" or state.winner >= 0: return false
	# Validate both decisions before changing either player's roster.
	if chooser != first_chooser(state): return false
	if chooser == -1:
		if starter != -1: return false
		starter = automatic_starter(state)
	elif starter not in [0, 1]: return false
	var home := recovering(state, 0)
	if home.size() > Config.CAP and (keep.size() != Config.CAP or home.filter(func(u): return u.id in keep).size() != Config.CAP): return false
	for seat in 2:
		var candidates := home if seat == 0 else recovering(state, seat)
		var moved: bool = not state.players[seat].recover.is_empty()
		if not moved and candidates.size() <= Config.CAP: continue
		var discarded := false
		var choices := keep
		if seat == 1 and candidates.size() > Config.CAP:
			choices = Catalog.strongest(state, candidates, Config.CAP).map(func(u): return u.id)
		for unit in candidates:
			if candidates.size() > Config.CAP and unit.id not in choices:
				if unit.name != "Drifter": discarded = true
				else: Memory.forget(state,seat,[Config.BASES[seat]],true)
				state.board.remove_unit(seat, unit, State.Board.Removal.DISCARD)
			elif unit in state.players[seat].recover:
				state.players[seat].recover.erase(unit)
				unit.at = Config.BASES[seat]
				state.players[seat].units.append(unit)
		if discarded: Memory.forget(state,seat,[Memory.RECOVERY,Config.BASES[seat]])
		elif moved: Memory.move(state,seat,[Memory.RECOVERY,Config.BASES[seat]])
	state.first = starter
	begin_round(state)
	return true

static func begin_round(state: State) -> void:
	state.round_number += 1
	state.active = state.first
	state.phase = "planning"
	state.note = ""
	for seat in 2:
		var player: Dictionary = state.players[seat]
		player.orders = Config.fresh_orders()
		state.unrevealed_orders[seat] = player.orders.duplicate()
