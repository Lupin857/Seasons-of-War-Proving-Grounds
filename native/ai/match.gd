extends "res://tests/map_ai_match_cost_test.gd"
## Private fixed development reference. Log only after the audited search.
var output: FileAccess

class RecordingBot extends AuditedBot:
	var trace_file: FileAccess

	func _choose(rules, formation_seat := -1) -> Array:
		var action := super._choose(rules,formation_seat)
		var index := last_report.map(func(row): return row.action).find(action)
		trace_file.store_line("R %d %d %s %d %d" % [
			seat,rules.state.round_number,rules.state.phase,index,last_report.size()])
		for x in last_report:
			trace_file.store_line(" ".join([x.tie,x.samples,x.wins,x.terminal,x.quick_wins,x.quick_losses,
				x.deep,x.deep_wins,x.probe_trials,x.probe_hits,x.replies,x.adaptations,x.follow_ons,
				x.get("tree_steps",0),x.get("tree_depth",0),x.get("tree_reserve",0),x.get("work",0),
				x.get("pass_probes",0),x.get("gear_combats",0),x.deep_quick,x.deep_quick_losses]))
		trace_file.flush()
		return action

func _make_bot(_level: String) -> AI:
	var bot := RecordingBot.new()
	bot.trace_file = output
	bot.seat = players.size()
	bot.policy = policies[bot.seat]
	bot.use_tree = bot.policy == "tree"
	players.append(bot)
	return bot

func _initialize() -> void:
	var seed_id := DEV_SEED
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-seed="): seed_id = int(arg.get_slice("=",1))
	var prefix := "" if seed_id == DEV_SEED else str(seed_id)+"-"
	output = FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/native-map/"+prefix+"match.trace"),FileAccess.WRITE)
	if output == null:
		quit(1)
		return
	options.goal = 10
	policies = ["tree","hard"]
	var tick := Time.get_ticks_usec()
	var row := _play(seed_id,["hard","hard"],false)
	var elapsed := Time.get_ticks_usec()-tick
	var error := _coverage_error(row) if row.error.is_empty() else str(row.error)
	if not error.is_empty() or row.winner < 0:
		printerr("FAIL match or search coverage ",error," winner=",row.winner)
		output.close()
		quit(1)
		return
	output.store_line("END " + " ".join([row.rounds,row.scores[0],row.scores[1],row.winner,
		players[0].calls,players[1].calls,players[0].work,players[1].work]))
	output.close()
	for bot in players:
		print("MATCH_SEAT ",JSON.stringify({"seat":bot.seat,"policy":bot.policy,"calls":bot.calls,
			"us":bot.elapsed,"work":bot.work,"branches":bot.digest.finish().hex_encode()}))
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(row))
	print("MATCH_COST ",JSON.stringify({"us":elapsed,"trace":digest.finish().hex_encode(),
		"seats":policies,"seed":row.seed,"goal":row.goal,"rounds":row.rounds,"battles":row.battles.size(),
		"scores":row.scores,"winner":row.winner}))
	print("PASS audited full match reference")
	quit()
