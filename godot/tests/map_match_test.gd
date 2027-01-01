extends SceneTree

const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
var failures := 0

func _initialize() -> void:
	test_board_and_match_isolation()
	test_base_routes()
	test_shop()
	test_round()
	for seed_value in [1, 3, 9]:
		test_full_match(seed_value)
	if failures == 0: print("PASS: Map isolation, movement, shop, round and AI matches")
	quit(1 if failures else 0)

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)

func test_board_and_match_isolation() -> void:
	var game := Rules.new(10, 1, false)
	var other := Rules.new(10, 1, false)
	var s := game.state
	var unit: Dictionary = s.players[0].units[0]
	s.phase = "move"
	s.order = {"action": "Mobilize", "at": 0, "seat": 0}
	check(not game.move([unit.id, unit.id]), "Duplicate unit IDs cannot move twice")
	check(game.move([unit.id]), "A Drifter can leave base for Pipe Spigot")
	check(s.board.location_of(unit) == 0 and game.at(0, 0) == [unit], "Both location queries agree")
	check(unit not in game.at(0, Rules.BASES[0]), "The previous location is empty of this unit")
	check(other.control(0) == -1 and other.state.phase == "planning", "The second match stays untouched")

func test_base_routes() -> void:
	for seat in 2:
		var game := Rules.new(10, 17, false)
		var home: int = Rules.BASES[seat]
		var unit: Dictionary = game.at(seat, home)[0]
		var s := game.state
		s.active = seat
		s.order = {"action":"Mobilize", "at":1, "seat":seat}
		s.phase = "move"
		check(unit not in game.origins(seat, 1) and not game.move([unit.id]), "No direct march from base to center")
		check(unit.at == home and s.phase == "move", "Rejected route leaves the unit and order untouched")
		s.phase = "produce_move"
		s.produce_moves = 2
		check(not game.can_produce_shift(unit.id, 1), "Pack Beasts uses the printed routes")
		for edge in [0, 2]:
			check(unit in game.origins(seat, edge) and game.can_produce_shift(unit.id, edge), "Base connects to either outer field")
			var scout := game.add_unit(seat, "Slinger", edge)
			check(scout in game.origins(seat, 1) and game.can_produce_shift(scout.id, home), "Outer fields connect to the center and base")
		var center := game.add_unit(seat, "Drifter", 1)
		check(not game.can_produce_shift(center.id, home), "No return from center directly to base")

func test_shop() -> void:
	var game := Rules.new(10, 4, false)
	var s := game.state
	s.phase = "resolve"
	s.board.stacks[Rules.BASES[0]].append({"action": "Shop", "seat": 0, "at": Rules.BASES[0]})
	check(game.reveal(Rules.BASES[0]) and game.draw_units(0, 1) and game.draw_units(0, 2), "Open the base shop")
	var index := game.shop_offers().find("Moisture Harvester")
	check(index >= 0 and not game.can_start_purchase(1, index), "Only the active player can shop")
	var cost := game.shop_price("Moisture Harvester")
	var player: Dictionary = s.players[0]
	player.water = cost - 1
	check(not game.can_start_purchase(0, index) and not game.buy(index), "Insufficient funds block purchase")
	check(s.market.market_buys == 1 and player.support.is_empty(), "Rejected purchase costs nothing")
	player.water = cost
	check(game.can_start_purchase(0, index) and game.buy(index), "Exact payment succeeds")
	check(player.water == 0 and s.market.market_buys == 0 and player.support == ["Moisture Harvester"], "Purchase settles once")
	game.finish_order()
	s.phase = "resolve"
	s.board.stacks[3].append({"action": "Shop", "seat": 0, "at": 3})
	s.active = 0
	s.market.row[0] = "Dowser's Blessing"
	check(game.reveal(3) and game.draw_units(0, 1) and game.draw_units(0, 1), "Draw a fresh hand")
	player.water = 1
	check(game.buy(4) and player.gear == ["Dowser's Blessing"] and player.arm == 0 and player.sh == 0, "Blessing is gear")

func test_round() -> void:
	var game := Rules.new(10, 8, false)
	var s := game.state
	game.add_unit(0, "Slinger", 0)
	s.phase = "resolve"
	s.board.stacks[Rules.BASES[1]].append({"action": "Produce", "at": Rules.BASES[1], "seat": 1})
	s.active = 1
	s.players[1].support.append("Dowser's Bathhouse")
	check(game.reveal(Rules.BASES[1]), "Resolve the final Produce")
	check(s.players[1].sh == 0, "Bathhouse only grants battle shields")
	check(s.phase == "score" and s.scores == [int(s.board.fields[0].vp), 0], "Only held fields score")
	check(game.first_chooser() == 1 and game.next_round([], 1, 0) and s.active == 0, "Trailing rival may give initiative back")
	check(s.players[0].water == 2 and s.players[1].water == 3, "Only produced water carries forward with starting reserves")

func test_full_match(seed_value: int) -> void:
	var game := Rules.new(10, seed_value)
	var ai := AI.new()
	ai.fast = true
	var s := game.state
	var battles := 0
	for step in 1000:
		match s.phase:
			"formation":
				var result := game.enter_battle([ai.formation(game, 0), ai.formation(game, 1)])
				game.finish_battle(result.battle)
				battles += 1
			"score":
				if s.winner >= 0:
					check(s.scores[s.winner] >= s.target and s.scores[s.winner] > s.scores[1 - s.winner], "Winner leads at target")
					check(battles > 0, "This fixture exercises combat")
					return
				var keep := game.strongest(game.recovering(0)).map(func(u): return u.id)
				if not game.next_round(keep, game.first_chooser(), ai.choose_starter(game)): break
			_: ai.resolve(game)
	check(false, "Seed %d failed to finish in phase %s" % [seed_value, s.phase])
