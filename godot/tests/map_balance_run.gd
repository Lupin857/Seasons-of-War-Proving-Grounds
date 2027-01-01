extends SceneTree
## Headless Map self-play. Each pair reuses its market seed with the bots reversed.
## Run via tools/test-map.ps1 with --seed=1 --pairs=1 --a=easy --b=easy --goal=10 --max-rounds=50.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const LEVELS := ["easy", "normal", "hard"]
var options := {"seed":1, "pairs":1, "a":"easy", "b":"easy", "goal":10, "max-rounds":50, "budget":1, "other-budget":1, "games":2}

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		if not arg.begins_with("--") or parts.size() != 2 or not options.has(parts[0]):
			printerr("Unknown balance option: ", arg)
			quit(2)
			return
		if parts[0] in ["a", "b"]:
			if parts[1] not in LEVELS:
				printerr("Expected easy, normal or hard: ", arg)
				quit(2)
				return
			options[parts[0]] = parts[1]
		else:
			# Seed zero asks the live game for a random seed and would break pairing.
			if not parts[1].is_valid_int() or int(parts[1]) < 1:
				printerr("Expected a positive integer: ", arg)
				quit(2)
				return
			options[parts[0]] = int(parts[1])

	if options.budget not in [1, 2, 4] or options["other-budget"] not in [1, 2, 4] or options.games not in [1,2]:
		printerr("Expected search budget 1, 2 or 4")
		quit(2)
		return
	for pair_index in int(options.pairs):
		for swap in [false, true].slice(0,options.games):
			var seats := [options.a, options.b]
			if swap: seats.reverse()
			var row := _play(options.seed + pair_index, seats, swap)
			print("OASIS_BALANCE ", JSON.stringify(row))
			if not row.error.is_empty():
				printerr("Failed balance match at seed ", row.seed, " swap=", swap, ": ", row.error)
				quit(1)
				return
	quit()

func _make_bot(level: String) -> AI:
	return AI.new(level)

func _play(seed_value: int, seats: Array, swap: bool) -> Dictionary:
	var rules := Rules.new(options.goal, seed_value, true)
	var state := rules.state
	var bots := [_make_bot(seats[0]), _make_bot(seats[1])]
	var budgets := [options.budget,options["other-budget"]]
	if swap: budgets.reverse()
	for i in 2: bots[i].budget_multiplier = budgets[i]
	var row := {
		"budgets":budgets, "choices":[],
		"seed":seed_value, "swap":swap, "seats":seats, "goal":state.target,
		"fields":state.board.fields.map(func(field): return field.name),
		"draft":[], "orders":[], "purchases":[], "scoring":[], "battles":[], "actions":[],
		"error":"", "winner":-1
	}
	var steps := 0
	while true:
		steps += 1
		if steps > 256:
			row.error = "Action limit in round %d phase %s seat %d" % [state.round_number,state.phase,state.active]
			break
		match state.phase:
			"formation":
				var fight := {"round":state.round_number,"at":state.battle.at,"attacker":state.battle.attacker}
				var formations := [bots[0].formation(rules,0),bots[1].formation(rules,1)]
				row.actions.append([state.round_number, "formation", formations.duplicate(true)])
				var result := rules.enter_battle(formations)
				fight.winner = result.battle.winner
				rules.finish_battle(result.battle)
				row.battles.append(fight)
			"score":
				row.scoring.append({
					"round":state.round_number, "first":state.first, "scores":state.scores.duplicate(),
					"water":[state.players[0].water,state.players[1].water],
					"fields":state.round_points.duplicate(true)
				})
				if state.winner >= 0:
					row.winner = state.winner
					break
				if state.round_number >= options["max-rounds"]:
					row.error = "Round limit reached without a winner"
					break
				var keep := rules.strongest(rules.recovering(0)).map(func(unit): return unit.id)
				row.actions.append([state.round_number, "recover", keep.duplicate()])
				var chooser: int = rules.first_chooser()
				var starter: int = bots[chooser].choose_starter(rules) if chooser >= 0 else -1
				if not rules.next_round(keep, chooser, starter):
					row.error = "Recovery or starter rejected in round %d" % state.round_number
					break
				row.actions.append([state.round_number - 1, "starter", chooser, state.first])
				steps = 0
			_:
				row.error = _decision(rules, bots[state.active], row)
				if not row.error.is_empty(): break
	row.rounds = state.round_number
	row.scores = state.scores
	return row

func _decision(rules: Rules, bot: AI, row: Dictionary) -> String:
	# A committed purchase can close an offer or trigger a fresh one. Capture the
	# active player's prices before dispatch. Telemetry never feeds back to AI.
	var state := rules.state
	var seat := state.active
	var phase := state.phase
	var picks := state.draft.duplicate() if phase == "draft" else []
	var offers := rules.shop_offers()
	var prices := offers.map(func(card): return rules.shop_price(card))
	var water_before: int = state.players[seat].water
	var available: Array = picks if phase == "draft" else offers.duplicate()
	var scores_before: Array = state.scores.duplicate()
	var legal := []
	for slot in available.size():
		legal.append(phase == "draft" or rules.can_start_purchase(seat, slot))
	var location := int(state.order.get("at", -1))
	var action := bot.resolve_action(rules)
	if action.is_empty():
		return "Missing or rejected action in round %d phase %s seat %d" % [state.round_number,phase,seat]
	row.actions.append([state.round_number, phase, seat, action.duplicate(true)])
	if action[0] == "draft" or (not available.is_empty() and action[0] in ["buy", "pass", "sell", "skip", "sell_support"]):
		row.choices.append({"seat":seat,"round":state.round_number,"phase":phase,
			"offers":available,"prices":[] if phase == "draft" else prices,
			"water":water_before,"scores":scores_before,"legal":legal,"action":action.duplicate(true)})
	match action[0]:
		"draft":
			row.draft.append({"seat":seat,"card":picks[action[1]]})
		"plan":
			row.orders.append({"seat":seat,"round":state.round_number,"action":action[1],"at":action[2]})
		"buy":
			var slot: int = action[1]
			row.purchases.append({"seat":seat,"round":state.round_number,"card":offers[slot],"price":prices[slot],"at":location})
	return ""
