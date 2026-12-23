extends RefCounted

const Player = preload("res://map/player_state.gd")
const Config = preload("res://map/config.gd")
const State = preload("res://map/game_state.gd")

# One short-lived resolver per event. Original slot numbers distinguish duplicate cards.
var state: State
var seat: int
var player: Dictionary
var live_slots: Array
var trigger: String

func _init(match_state: State, owner: int, event: String) -> void:
	state = match_state
	seat = owner
	player = state.players[seat]
	trigger = event
	live_slots = range(player.support.size())
	state.effect_log.clear()

func production_value() -> int:
	var total := 1
	for index in state.board.fields.size():
		if state.board.fields[index].name == "Pipe Spigot" and state.board.control(index) == seat: total += 1
	for title in player.support:
		for ability in state.cards[title].get("abilities", []):
			if ability.trigger != "PRODUCE": continue
			for effect in ability.effects:
				if effect.type == "GAIN_WATER": total += int(effect.amount)
	return total

func produce() -> int:
	var before := int(player.water)
	state.produce_moves = 0
	state.pack_route.clear()
	state.workshop_buys = 0
	Player.gain_water(player, 1)
	for i in state.board.fields.size():
		if state.board.control(i) != seat: continue
		match state.board.fields[i].name:
			"Pipe Spigot": Player.gain_water(player, 1)
			"Sump Tenement District":
				if state.board.at(seat, Config.BASES[seat]).size() < Config.CAP:
					state.board.add_unit(seat, "Drifter", Config.BASES[seat])
	resolve_supports()
	for unit in player.units:
		resolve_card(unit.name)
	return player.water - before

func resolve_supports(exclude := -1) -> void:
	# Removing a support shifts the live row. Skip its queued slot without
	# skipping the next card or accidentally activating a second copy twice.
	for slot in live_slots.duplicate():
		var index := live_slots.find(slot)
		if index >= 0 and index != exclude:
			resolve_card(player.support[index])

func resolve_card(source: String) -> void:
	for ability in state.cards[source].get("abilities", []):
		if ability.trigger != trigger: continue
		if ability.has("requires_support") and ability.requires_support not in player.support: continue
		for effect in ability.effects:
			var amount := _apply(effect, source)
			if amount > 0:
				state.effect_log.append({"trigger": trigger, "seat": seat, "source": source,
					"type": effect.type, "amount": amount})

func _apply(effect: Dictionary, source: String) -> int:
	var amount := int(effect.amount)
	match effect.type:
		"GAIN_WATER": Player.gain_water(player, amount)
		"GAIN_MIGHT": player.arm += amount
		"GAIN_SHIELD": player.sh += amount
		"WORKSHOP_BUY": state.workshop_buys += amount
		"GRANT_MOVE": state.produce_moves += amount
		_:
			push_error("Unknown effect %s on %s" % [effect.type, source])
			return 0
	return amount
