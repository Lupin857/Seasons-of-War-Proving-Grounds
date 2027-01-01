extends SceneTree
## Matched positions, not a win-rate estimate. A success means the real round
## scorer declared a winner this turn, irrespective of search estimates.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const World = preload("res://map/ai_world.gd")
const LEVELS := ["easy", "normal", "hard"]
const CASES := ["retain_center", "split_garrison", "hold", "buy_and_deploy"]
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: " + label)
		failures += 1

func _position(seat: int, scenario: String) -> Rules:
	var game := Rules.new(10, 47, false)
	var s := game.state
	s.first = seat
	s.active = seat
	s.round_number = 6
	s.scores = [9, 9]
	s.players[1 - seat].units[0].at = 2
	var own: Array = s.players[seat].units
	own[0].at = 1
	s.phase = "move"
	s.order = {"action":"Mobilize", "at":0, "seat":seat}
	match scenario:
		"retain_center":
			# Only the unit from Base can take the left field without
			# abandoning the center and leaving the final score tied.
			pass
		"split_garrison":
			# Overtime. Moving either one wins, moving both ties.
			s.scores = [10, 10]
			own[0].at = 0
			own[1].at = 0
			s.order.at = 1
		"hold":
			# Consolidating onto a field we already own forfeits the win.
			own[1].at = 0
		"buy_and_deploy":
			# One Water and one unit buy left. Only Pipewalker can take
			# the last open field before scoring. Use real shop commands.
			s.phase = "shop"
			s.order = {"action":"Shop", "at":Rules.BASES[seat], "seat":seat}
			s.market.open(false, 0)
			var hand := ["Novice Soldier", "Slinger", "Pipewalker", "Sellsword"]
			var deck: Array = s.market.unit_decks[0]
			for title in hand: deck.erase(title)
			s.market.unit_decks[0] = hand + deck
			check(game.draw_units(seat, 1) and game.draw_units(seat, 1) and game.buy(0), "Set up last buy")
	return game

func _play(level: String, seat: int, scenario: String) -> bool:
	var game := _position(seat, scenario)
	var ai := AI.new(level)
	ai.use_tree = "--tree" in OS.get_cmdline_user_args()
	var line := []
	var tag := "%s seat %d %s" % [level, seat, scenario]
	for step in 8:
		if game.state.phase == "score": break
		var action := ai.resolve_action(game)
		line.append(action)
		if action.is_empty(): break
	check(game.state.phase == "score", tag + " failed to finish " + str(line))
	var won := game.state.winner == seat
	print(tag, " -> ", line, " score ", game.state.scores)
	if level == "hard": check(won, tag + " missed a forced win")
	return won

func _private_position(seat: int, alternate: bool) -> Rules:
	var game := Rules.new(10, 73, false)
	var s := game.state
	var rival := 1 - seat
	s.first = rival
	s.active = rival
	check(game.place_order(rival, "Shop" if alternate else "Produce", 0), "Legal hidden order")
	var unit := "Slinger" if alternate else "Sellsword"
	s.market.unit_decks[0].erase(unit)
	s.players[rival].units[0].name = unit
	var gear := []
	for title in s.market.stock:
		if title in s.market.gear_names and title not in gear: gear.append(title)
	var hidden: String = gear[int(alternate)]
	s.market.stock.erase(hidden)
	s.players[rival].gear.append(hidden)
	if alternate:
		for deck in s.market.unit_decks: deck.reverse()
		s.market.stock.reverse()
		s.rng.randi()
	return game

func _snapshot(s) -> Array:
	return [s.rng.state, s.active, s.phase, s.players, s.board.stacks,
		s.market.row, s.market.stock, s.market.unit_decks, s.scores].duplicate(true)

func _privacy(seat: int) -> void:
	var a := _private_position(seat, false)
	var b := _private_position(seat, true)
	var sample := World.sample(a.state, 89)
	check(sample.players[1-seat].gear.size() == 1, "Preserve opposing gear count")
	check(_snapshot(sample) == _snapshot(World.sample(b.state, 89)), "Identical possible worlds for seat %d" % seat)
	var previous_samples := -1
	for level in LEVELS:
		var ai := AI.new(level)
		var before := _snapshot(a.state)
		var plan := ai.plan_order(a)
		var report: Array = ai.last_report.duplicate(true)
		var tag := "%s seat %d" % [level, seat]
		var samples := 0
		for item in report: samples += int(item.samples)
		check(samples > previous_samples, tag + " should evaluate more continuations than the preceding level")
		previous_samples = samples
		check(before == _snapshot(a.state) and a.can_place_order(seat, plan.action, plan.at), tag + " legal planning without side effects")
		var twin := AI.new() if level == "hard" else AI.new(level)
		check(twin.plan_order(b) == plan and twin.last_report == report, tag + " hidden data changed search")

func _initialize() -> void:
	for seat in 2: _privacy(seat)
	for level in LEVELS:
		var start := Time.get_ticks_msec()
		var wins := 0
		for seat in 2:
			for scenario in CASES: wins += int(_play(level, seat, scenario))
		print(level, " immediate wins ", wins, "/", CASES.size() * 2, " elapsed ms ", Time.get_ticks_msec() - start)
	if not failures: print("PASS: Map tactical positions and private information on both seats")
	quit(int(failures != 0))
