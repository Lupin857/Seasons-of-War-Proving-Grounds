extends RefCounted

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

static func next_round(state: State, keep: Array = []) -> bool:
	if state.phase != "score" or state.winner >= 0: return false
	var home := recovering(state, 0)
	if home.size() > Config.CAP and (keep.size() != Config.CAP or home.filter(func(u): return u.id in keep).size() != Config.CAP): return false
	for seat in 2:
		var candidates := recovering(state, seat)
		var choices := keep if seat == 0 else Catalog.strongest(state, candidates, Config.CAP).map(func(u): return u.id)
		for unit in candidates:
			if candidates.size() > Config.CAP and unit.id not in choices:
				state.board.remove_unit(seat, unit, State.Board.Removal.DISCARD)
			elif unit in state.players[seat].recover:
				state.players[seat].recover.erase(unit)
				unit.at = Config.BASES[seat]
				state.players[seat].units.append(unit)
	state.first = 1 - state.first
	begin_round(state)
	return true

static func begin_round(state: State) -> void:
	state.round_number += 1
	state.active = state.first
	state.phase = "planning"
	state.note = ""
	for seat in 2:
		var player: Dictionary = state.players[seat]
		Player.gain_water(player, 3)
		player.orders = {"Shop": 2, "Mobilize": 2, "Produce": 2}
