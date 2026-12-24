extends SceneTree

const Rules = preload("res://map_rules.gd")
const PIPE_SPIGOT := 0
const RIVAL_BASE := 4
var failures := 0

func _initialize() -> void:
	test_produce_destinations()
	test_mobilize_on_field()
	test_mobilize_on_rival_base()
	test_no_mobilize_left()
	test_during_battle()
	test_out_of_turn_order()
	test_preview_leaves_planning_unchanged()
	if failures == 0:
		print("PASS: all seven Map order placement tests")
	quit(1 if failures else 0)

func test_produce_destinations() -> void:
	for seat in 2:
		for destination in [-1, 0, 1, 2, 3, 4, 5]:
			var rules := Rules.new(10, 72173, false)
			rules.state.active = seat
			var expected: bool = destination in [0, 1, 2, Rules.BASES[seat]]
			var before := planning_snapshot(rules)
			check(rules.can_place_order(seat, "Produce", destination) == expected, "Produce preview %d at %d" % [seat, destination])
			check(rules.place_order(seat, "Produce", destination) == expected, "Produce placement %d at %d" % [seat, destination])
			if expected:
				check(rules.state.board.stacks[destination].back().action == "Produce", "Produce lands on the chosen stack")
			else:
				check(planning_snapshot(rules) == before, "Rejected Produce preserves planning")

func test_mobilize_on_field() -> void:
	# Arrange a fresh match with a fixed seed.
	var rules := Rules.new(10, 72173, false)

	# Act once.
	var accepted := rules.place_order(0, "Mobilize", PIPE_SPIGOT)

	# Assert the visible consequences of that action.
	check(accepted, "Pipe Spigot should accept Mobilize")
	check(rules.state.players[0].orders.Mobilize == 1, "Player 0 should have one Mobilize left")
	check(rules.state.board.stacks[PIPE_SPIGOT] == [{"seat": 0, "action": "Mobilize", "at": PIPE_SPIGOT}],
		"Pipe Spigot should hold exactly one Mobilize from player 0")
	check(rules.state.active == 1, "The rival should act next")

func test_mobilize_on_rival_base() -> void:
	var rules := Rules.new(10, 72173, false)
	expect_rejection(rules, RIVAL_BASE, "Rival base")

func test_no_mobilize_left() -> void:
	var rules := Rules.new(10, 72173, false)
	rules.state.players[0].orders.Mobilize = 0
	expect_rejection(rules, PIPE_SPIGOT, "Empty Mobilize supply")

func test_during_battle() -> void:
	var rules := Rules.new(10, 72173, false)
	rules.state.phase = "battle"
	expect_rejection(rules, PIPE_SPIGOT, "Battle phase")

func test_out_of_turn_order() -> void:
	var rules := Rules.new(10, 72173, false)
	rules.state.active = 1
	var before := planning_snapshot(rules)
	check(rules.can_place_order(1, "Mobilize", PIPE_SPIGOT), "The rival can make this move")
	check(not rules.can_place_order(0, "Mobilize", PIPE_SPIGOT), "Player 0 cannot preview it as legal")

	var accepted := rules.place_order(0, "Mobilize", PIPE_SPIGOT)

	check(not accepted, "Player 0 cannot act on the rival's turn")
	check(rules.state.active == 1, "The rival should still have the turn")
	check(rules.state.players == before.players, "Neither player should lose an order or resources")
	check(rules.state.board.stacks == before.stacks, "All battlefield and base stacks should stay unchanged")
	check(planning_snapshot(rules) == before, "An out-of-turn request must leave planning unchanged")

func test_preview_leaves_planning_unchanged() -> void:
	var rules := Rules.new(10, 72173, false)
	var before := planning_snapshot(rules)
	check(rules.can_place_order(0, "Mobilize", PIPE_SPIGOT), "Field should be a legal destination")
	check(not rules.can_place_order(0, "Mobilize", RIVAL_BASE), "Rival base should be illegal")
	check(planning_snapshot(rules) == before, "Preview should leave planning unchanged")

func expect_rejection(rules: Rules, location: int, scenario: String) -> void:
	var before := planning_snapshot(rules)
	var accepted := rules.place_order(0, "Mobilize", location)
	check(not accepted, scenario + " should reject Mobilize")
	check(planning_snapshot(rules) == before, scenario + " should leave planning unchanged")

func planning_snapshot(rules: Rules) -> Dictionary:
	# Deep copy so later edits to nested orders cannot change our baseline.
	return {
		"phase": rules.state.phase, "active": rules.state.active, "players": rules.state.players,
		"stacks": rules.state.board.stacks, "scores": rules.state.scores, "unit_decks": rules.state.market.unit_decks, "stock": rules.state.market.stock, "row": rules.state.market.row,
		"round": rules.state.round_number, "first": rules.state.first, "order": rules.state.order,
		"rng_state": rules.state.rng.state,
	}.duplicate(true)

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)
