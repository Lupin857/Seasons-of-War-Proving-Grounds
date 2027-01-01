extends "res://tests/map_formation_battle_test.gd"

func _show_score(scores: Array) -> void:
	var state = screen.rules.state
	state.phase = "score"
	state.first = 0
	state.active = 0
	state.scores = scores
	state.round_points.clear()
	for field in 3:
		state.round_points.append({"at":field, "seat":-1, "points":0})
	screen.render()
	await process_frame
	await process_frame
	if screen.rules.first_chooser() == 1:
		var deadline := Time.get_ticks_msec() + 10000
		while screen.table_bell.button.disabled and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not screen.table_bell.button.disabled, "Rival search finishes before next round is offered")

func _capture(tag: String) -> void:
	if "--capture" not in OS.get_cmdline_user_args(): return
	await RenderingServer.frame_post_draw
	var name := "initiative-" + tag + "-" + str(root.size.x) + ".png"
	var path := ProjectSettings.globalize_path("res://../.playtest/" + name)
	check(root.get_texture().get_image().save_png(path) == OK, "Saved " + name)

func _space() -> void:
	for down in [true,false]:
		var key := InputEventKey.new()
		key.keycode = KEY_SPACE
		key.pressed = down
		root.push_input(key,true)

func _click(words: String) -> void:
	if is_instance_valid(screen.modal):
		for item in screen.modal.find_children("*","Button",true,false):
			if item.text != words: continue
			var point: Vector2 = item.get_global_rect().get_center()
			mouse(point,false)
			mouse(point,true,true)
			mouse(point,false,true)
			return
	check(false, "Missing button " + words)

func _advance(kind: String) -> void:
	var state = screen.rules.state
	var current: int = state.round_number
	var expected := 1
	if kind == "human":
		check(screen.table_bell.button.disabled, "No default starter")
		_space()
		check(state.phase == "score", "Space cannot choose a starter")
		_click("Go second")
	else:
		if kind == "rival": expected = screen.ai.choose_starter(screen.rules)
		_space()
	check(state.round_number == current+1 and state.phase == "planning" and state.active == expected and state.first == expected, kind + " starts as chosen")
	await process_frame
	await process_frame

func _recovery() -> void:
	var game = screen.rules
	var state = game.state
	var current: int = state.round_number
	while game.recovering(0).size() <= Rules.CAP:
		game.add_unit(0,"Drifter",Rules.BASES[0])
	await _show_score([1,2])
	_click("Go second")
	await process_frame
	await process_frame
	_space()
	_click("Cancel")
	await process_frame
	await process_frame
	_space()
	check(state.round_number == current and game.recovering(0).size() > Rules.CAP, "Cancel keeps units and round")
	_click("Go first")
	await process_frame
	await process_frame
	if not check(is_instance_valid(screen.modal), "Choose five after revising starter"): return
	var options = screen.modal.find_children("*","CheckButton",true,false)
	if not check(options.size() > Rules.CAP, "Overflow list visible"): return
	for i in Rules.CAP: options[i].button_pressed = true
	await process_frame
	_space()
	check(state.round_number == current+1 and state.first == 0 and state.active == 0 and game.recovering(0).size() == Rules.CAP, "Space commits five with revised starter")
	for i in 6: await process_frame

func _rival_opens() -> void:
	var state = screen.rules.state
	for stack in state.board.stacks: stack.clear()
	await _show_score([1,2])
	screen.pending_ai = false
	screen.ai.fast = true
	_click("Go second")
	var deadline := Time.get_ticks_msec()+10000
	while (screen.pending_ai or screen.placing_order or screen.resolving_motion or state.active == 1) and Time.get_ticks_msec() < deadline:
		await process_frame
	var orders := []
	for stack in state.board.stacks: orders.append_array(stack)
	check(state.phase == "planning" and state.first == 1 and state.active == 0 and orders.size() == 1 and orders[0].seat == 1,
		"Rival places exactly one opening order and hands planning to you")
	check(not screen.pending_ai and not screen.placing_order and not screen.resolving_motion, "Rival placement settled")

func run() -> void:
	root.size = Vector2i(3440,1440) if "--wide" in OS.get_cmdline_user_args() else Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	var cases := [["human",[1,2]],["rival",[2,1]],["tie",[2,2]]]
	for row in cases:
		await _show_score(row[1])
		check(is_instance_valid(screen.modal), "Score overlay visible")
		await _capture(row[0])
		if row[0] == "human":
			var intervals := []
			for i in 40:
				var start := Time.get_ticks_usec()
				await process_frame
				intervals.append((Time.get_ticks_usec()-start)*0.001)
			intervals.sort()
			print("Score ",root.size," mean ms ",intervals.reduce(func(a,b): return a+b)/40.0,
				" p95 ms ",intervals[37]," draws ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				" VRAM bytes ",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	Motion.preview.animations = false
	for row in cases:
		await _show_score(row[1])
		await _advance(row[0])
	await _recovery()
	await _rival_opens()
	Motion.preview.clear()
	app.queue_free()
	for i in 6: await process_frame
	if failures == 0: print("PASS: score presentation")
	quit(failures)
