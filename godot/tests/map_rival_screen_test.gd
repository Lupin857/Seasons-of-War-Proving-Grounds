extends SceneTree
# Plays a whole Map vs. Rival match through the real map screen: the rival
# thinks across frames on screen, and a scripted player makes seat 0's moves
# through the same rules. Checks the match finishes and the rival acted in
# every phase it owns, battles included.

const Shop = preload("res://shop.tscn")
const Motion = preload("res://game_motion.gd")
const Moves = preload("res://map_moves.gd")
const Rival = preload("res://map_rival.gd")
const Draft = preload("res://mobilize_draft.gd")
const Playback = preload("res://battle_screen.gd")

var failures := 0

func check(value: bool, detail: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: " + detail)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var app = Shop.instantiate()
	root.add_child(app)
	await process_frame
	Motion.preview["animations"] = false
	app._start_map(6, false, "hasty")
	var map = app.map_screen
	var rules = map.rules
	var player := Rival.new("novice", 3)
	var battles := 0
	var rival_moves := 0
	var start := Time.get_ticks_msec()
	while rules.winner < 0 and Time.get_ticks_msec() - start < 240000:
		await process_frame
		if map.resolving_motion or map.placing_order: continue
		match rules.phase:
			"formation":
				var draft := Draft.new()
				var bonus: Dictionary = rules.battle_bonuses(0)
				draft.configure_map(rules.combat, rules.battle.armies[0],
					{"arm": rules.players[0].arm + bonus.arm, "sh": rules.players[0].sh + bonus.sh}, rules.players[0].gear)
				draft.deck = player.choose_lineup(rules, 0)
				await map._launch_battle(null, draft)
			"battle":
				var screens: Array = map.content.find_children("*", "", true, false).filter(func(node): return node is Playback)
				if not screens.is_empty():
					battles += 1
					screens[0].proceed.emit()
			"score":
				map._start_next_round()
				if rules.phase == "score" and rules.winner < 0:
					rules.next_round(Moves.round_keep(rules, 0))
					map.render()
			_:
				if rules.active == 0 and not map.pending_ai:
					Moves.apply(rules, player.decide(rules))
					map.render()
				elif rules.active == 1 and not map.pending_ai:
					map.render()
		rival_moves = map.rival.decisions
	check(rules.winner >= 0, "the match finishes on screen (round %d, scores %s)" % [rules.round_number, rules.scores])
	check(battles > 0, "battles play through the screen (%d)" % battles)
	check(rival_moves > 10, "the on-screen rival made its own decisions (%d)" % rival_moves)
	Motion.preview.clear()
	app.queue_free()
	await process_frame
	if failures == 0: print("MAP rival plays a full match on screen (%d rival decisions, %d battles)" % [rival_moves, battles])
	quit(failures)
