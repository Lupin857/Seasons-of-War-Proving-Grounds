extends "res://tests/map_balance_run.gd"
## Fixed, non-confirmatory timing workload. Reuse live match progression.
class TimedBot extends AI:
	var elapsed := 0
	var calls := 0
	var work := 0
	var invalid := 0
	var digest := HashingContext.new()
	func _init() -> void:
		super("hard")
		digest.start(HashingContext.HASH_SHA256)
	func _choose(rules, formation_seat := -1) -> Array:
		var tick := Time.get_ticks_usec()
		var result := super._choose(rules,formation_seat)
		elapsed += Time.get_ticks_usec() - tick
		calls += 1
		for branch in last_report:
			work += branch.samples + branch.probe_trials
			invalid += branch.invalid
		digest.update(var_to_bytes([result,last_report]))
		if calls % 25 == 0: print("SPEED_PROGRESS ",use_tree," ",calls," ",elapsed)
		return result

var players := []

func _make_bot(_level: String) -> AI:
	var bot := TimedBot.new()
	bot.use_tree = players.size() == int("--swap" in OS.get_cmdline_user_args())
	players.append(bot)
	return bot

func _initialize() -> void:
	var tick := Time.get_ticks_usec()
	var row := _play(538733,["hard","hard"],"--swap" in OS.get_cmdline_user_args())
	var elapsed := Time.get_ticks_usec()-tick
	if not row.error.is_empty() or row.winner < 0:
		printerr("FAIL ",row.error)
		quit(1)
		return
	var trace := HashingContext.new()
	trace.start(HashingContext.HASH_SHA256)
	trace.update(var_to_bytes(row))
	for bot in players:
		if bot.invalid:
			printerr("FAIL invalid trials ",bot.invalid)
			quit(1)
			return
		print("SPEED_ENGINE ",JSON.stringify({"tree":bot.use_tree,"us":bot.elapsed,"calls":bot.calls,
			"work":bot.work,"branches":bot.digest.finish().hex_encode()}))
	print("SPEED_MATCH ",JSON.stringify({"us":elapsed,"trace":trace.finish().hex_encode(),
		"rounds":row.rounds,"scores":row.scores,"seed":row.seed,"swap":row.swap}))
	print("PASS full match speed fixture")
	quit()
