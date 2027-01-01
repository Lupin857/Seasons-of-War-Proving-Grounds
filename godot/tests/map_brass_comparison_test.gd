extends "res://tests/map_formation_battle_test.gd"

# The smaller fixture produces paired PNGs. Pass --gpu for additional
# ultrawide viewport timings (not desktop presentation or a fullscreen run).
func run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("FAIL: use -Rendered for the brass comparison")
		quit(1)
		return
	Motion.preview.animations = true
	await _fixture(Vector2i(1920,1080),false)
	if "--gpu" in OS.get_cmdline_user_args() and not failures:
		await _fixture(Vector2i(3440,1440),true)
	if not failures: print("PASS: fixed-pose Open tent brass A/B")
	quit(failures)

func _fixture(size_px: Vector2i, profile: bool) -> void:
	seed(472391)
	root.size = size_px
	root.content_scale_size = size_px
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var tuning = screen.hover_preview.tuning
	tuning._set_lighting(tuning.daylight_settings("Open tent"))
	await create_timer(1.8).timeout
	check(root.get_texture().get_size() == Vector2(size_px),"Actual render size %s requested %s" % [root.get_texture().get_size(),size_px])
	await _compare("board",profile)
	var state = screen.rules.state
	state.active = 0
	state.phase = "resolve"
	for stack in state.board.stacks: stack.clear()
	for seat in 2:
		state.board.stacks[3+seat].append({"action":"Shop","seat":seat,"at":3+seat})
	screen.render()
	await process_frame
	check(screen.rules.reveal(3),"Reveal Shop")
	screen.render()
	await create_timer(2.).timeout
	check(screen.merchant.can_finish(screen),"Shop settled")
	await _compare("shop",profile)
	app.queue_free()
	for i in 6: await process_frame

func _compare(scene: String, profile: bool) -> void:
	var tuning = screen.hover_preview.tuning
	var camera: Transform3D = screen.table.cam.global_transform
	var tray: Node3D
	var pose: Transform3D
	if scene == "shop":
		tray = screen.merchant.group.get_node("MerchantTray")
		pose = tray.global_transform
	paused = true
	var vp := root.get_viewport_rid()
	var reference: Image
	if profile: RenderingServer.viewport_set_measure_render_time(vp,true)
	var passes := [0,1,0,1,0,1] if profile else [0,1]
	for value in passes:
		tuning._set_lighting({"light_brass_mix":float(value)})
		var label := "before" if value == 0 else "after"
		check(is_equal_approx(tuning.lighting.light_brass_mix,float(value)),"F6 mix "+label)
		for i in (16 if profile else 6): await RenderingServer.frame_post_draw
		check(screen.table.cam.global_transform == camera,"Camera fixed")
		if tray: check(tray.global_transform == pose,"Shop pose fixed")
		if profile:
			var times := PackedFloat64Array()
			for i in 36:
				await RenderingServer.frame_post_draw
				var ms := RenderingServer.viewport_get_measured_render_time_gpu(vp)
				if ms > 0: times.append(ms)
			times.sort()
			if times.size() == 36:
				print("GPU 3440x1440 %s %s median %.3f ms p95 %.3f ms" % [scene,label,(times[17]+times[18])*.5,times[34]])
			else:
				print("GPU timing unavailable ",scene," ",label)
		else:
			var frame := root.get_texture().get_image()
			var path := ProjectSettings.globalize_path("res://../.playtest/brass-%s-%s.png" % [scene,label])
			check(frame.save_png(path)==OK,"Saved "+path)
			if value == 0:
				reference = frame
			else:
				check(reference.get_data()!=frame.get_data(),"Visible brass change "+scene)
	if profile: RenderingServer.viewport_set_measure_render_time(vp,false)
	paused = false
