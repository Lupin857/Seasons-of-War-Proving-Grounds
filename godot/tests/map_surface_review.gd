extends "res://tests/map_formation_battle_test.gd"

# Fixed readback and uncapped GPU timings. Do not capture during measurement.
func run() -> void:
	seed(540314)
	var bench := "--bench" in OS.get_cmdline_user_args()
	if bench:
		root.mode = Window.MODE_FULLSCREEN
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		await create_timer(.5).timeout
		check(root.size == DisplayServer.screen_get_size() and root.mode==Window.MODE_FULLSCREEN,"Fullscreen")
	else:
		root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var tuning = screen.hover_preview.tuning
	for i in tuning.pages.get_tab_count():
		if tuning.pages.get_tab_title(i) == "Lighting": tuning.pages.current_tab = i
	var saved: Dictionary = tuning.lighting.duplicate()
	for k in saved:
		if not str(k).begins_with("light_"): continue
		var slider: HSlider = tuning._sliders[k]
		check(is_equal_approx(slider.value,saved[k]),"Saved value "+k)
		if k.begins_with("light_window_") or k.begins_with("light_fabric_") or k.begins_with("light_walnut_") or k.begins_with("light_paper_"):
			slider.value = slider.max_value
			check(is_equal_approx(tuning.current_settings()[k],slider.max_value),"Send "+k)
			slider.value = saved[k]
	tuning._set_lighting(tuning.daylight_settings("Open tent"))
	await create_timer(2.).timeout
	paused = true
	var cam: Transform3D = screen.table.cam.global_transform
	var sun: Transform3D = screen.table.sun.global_transform
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	print("SURFACE ",root.size," mode ",root.mode," focus ",root.has_focus()," scale ",root.scaling_3d_scale)
	var runs := ["previous","revised","parallax","walnut","paper","cards","rugs","folds"]
	if bench: runs = ["previous","revised","parallax","parallax","revised","previous"]
	for tag in runs:
		tuning._surface_preset(0)
		match tag:
			"revised": tuning._surface_preset(1)
			"parallax": tuning._surface_preset(2)
			"cards": tuning._set_lighting({"light_window_mix":1.})
			"walnut": tuning._set_lighting({"light_walnut_mix":1.})
			"paper": tuning._set_lighting({"light_fold_depth":.75,"light_paper_creases":1.35})
			"folds": tuning._set_lighting({"light_fold_depth":.75,"light_paper_creases":1.35,"light_paper_parallax":1.})
			"rugs": tuning._set_lighting({"light_thread_depth":.85,"light_fabric_mix":1.})
		for i in (35 if bench else 8): await RenderingServer.frame_post_draw
		check(cam==screen.table.cam.global_transform and sun==screen.table.sun.global_transform,"Camera and sun locked")
		if bench:
			var gpu := PackedFloat64Array()
			var wall := PackedFloat64Array()
			var last := Time.get_ticks_usec()
			for i in 120:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				wall.append((now-last)*.001)
				last = now
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			gpu.sort()
			wall.sort()
			print("TIMING ",tag," viewport GPU median/p95 ms ",gpu[60]," ",gpu[113]," frame median/p95 ms ",wall[60]," ",wall[113])
		else:
			var frame := root.get_texture().get_image()
			var file := ProjectSettings.globalize_path("res://../.playtest/surface-"+tag+".png")
			check(frame.save_png(file)==OK,"Saved "+tag)
	paused = false
	app.queue_free()
	for i in 5: await process_frame
	if not failures: print("PASS: surface comparison")
	quit(failures)
