extends RefCounted

const Battle = preload("res://map/battle_effects.gd")
const Gear = preload("res://map/equipment.gd")
const Player = preload("res://map/player_state.gd")
const Orders = preload("res://map/order_rules.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")
const Memory = preload("res://map/battle_memory.gd")

static func prepare_armies(state: State) -> void:
	for seat in 2:
		var army: Array = state.battle.armies[seat]
		var bonus := {"arm":0, "sh":0}
		for unit in army:
			if unit.name == "Drill Instructor": bonus.arm += 1
		for title in state.players[seat].support:
			for ability in state.cards[title].get("abilities", []):
				if ability.trigger != "BEFORE_BATTLE": continue
				for effect in ability.effects:
					match effect.type:
						"GAIN_MIGHT": bonus.arm += int(effect.amount)
						"GAIN_SHIELD": bonus.sh += int(effect.amount)
						"SUMMON_DRIFTER":
							if army.size() < Config.CAP:
								army.append({"name":"Drifter","id":-1-army.size(), "gear":"", "at":state.battle.at})
		state.battle.bonuses.append(bonus)

static func battle_bonuses(state: State, seat: int) -> Dictionary:
	var amount := {"arm": 0, "sh": 0}
	match state.board.fields[state.battle.at].name:
		"The Ribs":
			if seat == state.battle.attacker and state.battle.get("attack_size", state.battle.armies[seat].size()) <= 2: amount.arm = 2
		"The Yard": amount.arm = 1
		"The Great Crossing":
			if seat != state.battle.attacker: amount.sh = 1
	if state.battle.has("bonuses"):
		for key in amount: amount[key] += state.battle.bonuses[seat][key]
	return amount

static func enter_battle(state: State, formations: Array, capture_frames := true) -> Dictionary:
	var playback := {"map_mode": true, "first": state.first, "round": state.round_number, "raid": false,
		"raid_attacker": state.battle.attacker, "players": [{"caravan": {}}, {"caravan": {}}],
		"labels": Config.SEATS, "scores": state.scores, "phase": "battle"}
	playback.battlefield = state.board.location_name(state.battle.at)
	for seat in 2:
		var player: Dictionary = state.players[seat]
		var pool: Array = player.gear.duplicate()
		var bonus := battle_bonuses(state, seat)
		for unit in state.battle.armies[seat]:
			pool.append_array(Gear.items(unit))
		var spent := {"arm": 0, "sh": 0}
		for entry in formations[seat]:
			var unit: Dictionary = state.battle.armies[seat].filter(func(candidate): return candidate.id == entry.map_id)[0]
			Gear.assign(unit, Gear.items(entry))
			for item in Gear.items(unit):
				pool.erase(item)
				# Both lineups are now public. A matching copy may no longer
				# be spare, even when the item breaks during this battle.
				state.seen_gear[seat].erase(item)
			for token in spent: spent[token] += entry.get(token, 0)
		player.gear = pool
		for token in spent: player[token] -= maxi(0, spent[token] - bonus[token])
	var resolver := Battle.new()
	resolver.capture_frames = capture_frames
	playback.battle = resolver.resolve(playback, formations, state.combat)
	playback.battle.defeated_gear = resolver.defeated_gear
	playback.battle.discarded = resolver.lost_equipment
	playback.battle.water = resolver.water
	for seat in 2:
		resolver.water[seat] += resolver.losses[seat] * state.players[seat].support.count("Altar of Sublimation")
	state.phase = "battle"
	return playback

static func finish_battle(state: State, result: Dictionary) -> void:
	if state.phase != "battle": return
	var field: int = state.battle.at
	var attacker: int = state.battle.attacker
	for seat in 2:
		var survivor_ids: Array = result.map_survivors[seat].map(func(unit): return unit.map_id)
		var origins := []
		var token_origins := []
		var surviving_tokens := []
		var player: Dictionary = state.players[seat]
		Player.gain_water(player, result.get("water", [0, 0])[seat])
		for unit in state.battle.armies[seat]:
			player.discard.append_array(result.get("discarded", {}).get(unit.id, []))
			if unit.id < 0: continue
			if unit.name == "Drifter" and unit.at not in token_origins: token_origins.append(unit.at)
			if unit.name != "Drifter" and unit.at not in origins: origins.append(unit.at)
			if unit.id not in survivor_ids:
				Gear.assign(unit, result.get("defeated_gear", {}).get(unit.id, Gear.items(unit)))
				state.board.remove_unit(seat, unit, State.Board.Removal.BATTLE)
			else:
				var survivor: Dictionary = result.map_survivors[seat][survivor_ids.find(unit.id)]
				Gear.assign(unit, Gear.items(survivor))
				if seat == attacker and result.winner == attacker: unit.at = field
				if unit.name == "Drifter": surviving_tokens.append(unit)
		if not origins.is_empty(): Memory.reveal(state,seat,origins)
		for survivor in result.map_survivors[seat]:
			if survivor.map_id < 0 and result.winner == seat:
				if state.board.at(seat, field).size() < Config.CAP:
					var token := state.board.add_unit(seat, "Drifter", field)
					Gear.assign(token, Gear.items(survivor))
					surviving_tokens.append(token)
				else: player.gear.append_array(Gear.items(survivor))
		Memory.reveal_tokens(state,seat,token_origins,surviving_tokens)
	state.note = result.reason
	state.battle.clear()
	Orders.finish_order(state)
