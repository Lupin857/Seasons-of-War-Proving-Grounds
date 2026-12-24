extends RefCounted

const Rules = preload("res://map_rules.gd")

static func create(crowded: bool) -> Rules:
	var game := Rules.new(10, 42, false)
	var state := game.state
	state.round_number = 2
	state.scores = [1, 1]
	state.players[0].water = 5
	state.players[0].support = ["Ration Line", "Smithy"]
	state.players[1].support = ["Moisture Harvester"]
	for title in ["Slinger", "Field Medic", "Recruiter"]:
		game.add_unit(0, title, 0)
	game.add_unit(1, "Man-at-arms", 1)
	game.add_unit(1, "Pipewalker", 2)
	game.add_unit(1, "Sellsword", 2)
	if crowded:
		for title in ["Ambusher", "Sump Guardsman"]:
			game.add_unit(0, title, 0)
		state.players[0].support.append_array(["Moisture Harvester", "Wind Farm", "The Fence"])
		for title in ["Slinger", "Field Medic", "Recruiter", "Ambusher"]:
			game.add_unit(1, title, 1)
	# Cards already in play are no longer in the shared decks.
	for player in state.players:
		for unit in player.units:
			if unit.name == "Drifter": continue
			state.market.unit_decks[int(state.cards[unit.name].cost) - 1].erase(unit.name)
		for title in player.support:
			if title in state.market.stock: state.market.stock.erase(title)
			else: state.market.row.erase(title)
	state.market.refill()
	# Seed actual orders through the game so remaining hand counts are correct.
	game.place_order(0, "Shop", 0)
	game.place_order(1, "Mobilize", 0)
	game.place_order(0, "Mobilize", 1)
	game.place_order(1, "Shop", 1)
	return game
