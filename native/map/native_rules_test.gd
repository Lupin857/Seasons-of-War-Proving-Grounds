extends "res://tests/manual_test.gd"
## Reuse the match reference and full comparison, routing actions through
## the same Rules methods the shared screen calls.
const Native = preload("res://native_rules.gd")
var native := Native.new(10,SEED,true)
var playback := {}

func advance() -> String:
	var s := rules.state
	var revision := client.revision
	match s.phase:
		"formation":
			var left := select_command(0)
			var right := select_command(1)
			if left.is_empty() or right.is_empty(): return "formation trace"
			var teams := [left[1],right[1]]
			var capture := battles % 2 == 0
			var invalid := teams.duplicate(true)
			invalid[1][0].map_id = 0
			if not rejected(not native.enter_battle(invalid,capture).is_empty(),revision): return "partial formation"
			playback = native.enter_battle(teams.duplicate(true),capture)
			if playback.is_empty(): return "formation"
			var expected := rules.enter_battle(teams,capture)
			outcome = expected.battle
			if expected != playback: return first_difference(expected,playback,"playback")
			if playback.battle.frames.is_empty() == capture: return "capture toggle"
			battles += 1
		"battle":
			var altered: Dictionary = playback.battle.duplicate(true)
			altered.water[0] += 1
			native.finish_battle(altered)
			if client.revision != revision or native.state.phase != "battle": return "forged result"
			native.finish_battle(playback.battle)
			native.finish_battle(playback.battle)
			rules.finish_battle(outcome)
			outcome = {}
		"score":
			var chooser := rules.first_chooser()
			var starter := -1
			if chooser >= 0:
				var pick := select_command(chooser)
				if pick.is_empty(): return "starter trace"
				starter = pick[1]
			var keep := rules.strongest(rules.recovering(0)).map(func(u): return u.id)
			if not native.next_round(keep,chooser,starter) or not rules.next_round(keep,chooser,starter): return "recovery"
			rounds += 1
		_:
			var action := select_command(s.active)
			if action.is_empty(): return "decision"
			if not Search.apply(native,action.duplicate(true)) or not Search.apply(rules,action): return "apply " + str(action[0])
	if client.revision != revision + 1: return "revision"
	steps += 1
	if not native.is_ready(): return "native session lost"
	return differences()

func replay() -> String:
	for invalid in [Native.new(10,SEED,false),Native.new(10,0,true),Native.new(10,SEED,true,rules.state)]:
		if invalid.is_ready() or invalid.state != null or invalid.pick_draft(0,0): return "unsupported setup"
	if not native.is_ready(): return native.failure
	client = native.client
	if not client.configure(0,"hard",false,true) or not client.configure(1,"hard"): return "AI settings"
	if not native.add_unit(0,"Drifter",3).is_empty() or native.pick_draft(1,0): return "draft validation"
	var error := differences()
	if not error.is_empty(): return error
	reference = FileAccess.open("res://tests/match.trace",FileAccess.READ)
	if reference == null: return "trace"
	while rules.state.winner < 0 and steps < 3000:
		error = advance()
		if not error.is_empty(): return error
	if not reference.get_line().begins_with("END ") or calls != [101,121]: return "decision count"
	if battles != 6 or rounds != 6 or native.state.scores != [10,8] or native.state.winner != 0: return "totals"
	return ""

func _initialize() -> void:
	var error := replay()
	if not native.close() or native.is_ready() or native.pick_draft(0,0): error += " release"
	if reference != null: reference.close()
	if not error.is_empty():
		printerr("FAIL native rules ",steps," ",error)
		quit(1)
		return
	print("PASS native rules ",steps," transitions, ",battles," battles, forged results rejected")
	quit()
