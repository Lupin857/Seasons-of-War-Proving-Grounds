extends "res://tests/map_hand_test.gd"

const Tray = preload("res://map/merchant_tray.gd")

func measure(label: String) -> void:
	var times := PackedFloat64Array()
	var last := Time.get_ticks_usec()
	var late := 0
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var gpu := PackedFloat64Array()
	for i in 330:
		await process_frame
		var start := Time.get_ticks_usec()
		if label == "drag":
			mouse(Vector2(1720 + 1040*sin(i*.05),710+95*cos(i*.07)),true,true)
		elif label == "pointer":
			mouse(Vector2(45 + i%90, 80+i%70),false,true)
		var input := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i >= 30:
			var ms := (now-last)*.001
			times.append(ms)
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			if i >= 150 and i < 156 and "--trace" in OS.get_cmdline_user_args():
				print(label," gap/input/render/gpu ms ",(start-last)*.001," ",(input-start)*.001," ",(now-input)*.001," ",gpu[-1])
			if ms > 1000./60.: late += 1
		last = now
	times.sort()
	gpu.sort()
	print("GPU median / p95 ",gpu[149]," ",gpu[284]," VRAM MB ",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.)
	RenderingServer.viewport_set_measure_render_time(vp,false)
	print("NATIVE ",label," median/p95/p99 %.2f / %.2f / %.2f ms, late %d/300" % [times[149],times[284],times[296],late])

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Use tools/test-map.ps1 -Rendered for native frame timings")
		quit(1)
		return
	var a = Tray.make(10,5)
	var b = Tray.make(10,5)
	var c = Tray.make(11,5)
	check(a.mesh == b.mesh and a.material_override != b.material_override and b.mesh != c.mesh,"Tray cache invalidation")
	for item in [a,b,c]: item.free()
	Engine.max_fps = 0
	if "--keep-vsync" not in OS.get_cmdline_user_args():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("VSync mode ",DisplayServer.window_get_vsync_mode())
	root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	await create_timer(1.).timeout
	var tuning = screen.hover_preview.tuning
	var panel = tuning.diagnostics
	check(not panel.is_processing(),"Diagnostics start off")
	check(root.msaa_3d == Viewport.MSAA_4X and root.size.x == 3440 and root.scaling_3d_scale == 1.0,"Native 4x MSAA")
	await measure("idle")
	await measure("pointer")
	var card = screen.hand_meshes[0][0].mesh
	var start := visible_point(card)
	mouse(start,false,true)
	mouse(start,true)
	mouse(start+Vector2.UP*30,true,true)
	await create_timer(.45).timeout
	check(screen.drag_mesh == card,"Started drag")
	await measure("drag")
	root.gui_cancel_drag()
	await create_timer(.7).timeout
	tuning.pages.current_tab = tuning.pages.get_tab_count()-1
	tuning._panel.show()
	for i in 635: await process_frame
	check(panel.samples.size() == 600 and panel.gpu_times.size() == 600 and not tuning._copy.get_parent().visible,"Performance samples and actions")
	print(panel.headline.text," ",panel.details.text)
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/performance.png"))
	panel.pin.button_pressed = true
	tuning._panel.hide()
	check(panel.overlay.is_visible_in_tree() and panel.is_processing(),"Pinned monitor")
	panel.pin.button_pressed = false
	check(not panel.is_processing() and not panel.overlay.visible,"Stopped monitor")
	tuning._reset()
	check(panel.samples.is_empty(),"Clear")
	tuning.pages.current_tab = 0
	check(tuning._copy.get_parent().visible,"Settings actions restored")
	app.queue_free()
	for i in 4: await process_frame
	quit(failures)
