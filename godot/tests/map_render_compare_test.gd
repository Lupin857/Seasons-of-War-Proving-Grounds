extends "res://tests/map_hand_test.gd"

func _run() -> void:
	Engine.max_fps = 0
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
	var sun = screen.table.sun
	var saved := [sun.shadow_enabled,sun.light_angular_distance,screen.map_environment.ssao_enabled,root.msaa_3d,Feel.values.density_fx,root.scaling_3d_scale,DisplayServer.window_get_vsync_mode(),Engine.max_fps]
	tuning.pages.current_tab = tuning.pages.get_tab_count()-1
	tuning._panel.show()
	print("BASE ",saved," ",root.size)
	var sequence := [0,1,2,0,3,6,0,4,5,0,7,8,0,9,0]
	var drag := "--drag" in OS.get_cmdline_user_args()
	if drag:
		sequence = [0,8,0,8,0]
		panel.pin.button_pressed = true
		tuning._panel.hide()
		var card = screen.hand_meshes[0][0].mesh
		var start := visible_point(card)
		mouse(start,false,true)
		mouse(start,true)
		mouse(start+Vector2.UP*30,true,true)
		await create_timer(.45).timeout
		check(screen.drag_mesh == card,"Dragging a real hand card")
	if "--repeat" in OS.get_cmdline_user_args():
		sequence = [0,8,0,8,0,7,5,1,0]
	for index in sequence:
		panel.picker.item_selected.emit(index)
		panel.clear_history()
		for i in 180 if drag else 140:
			await process_frame
			if drag: mouse(Vector2(1720+1000*sin(i*.05),700+90*cos(i*.07)),true,true)
		var frames: PackedFloat64Array = panel.samples.slice(-100)
		var gpu: PackedFloat64Array = panel.gpu_times.slice(-100)
		check(frames.size()==100 and panel.picker.selected == index,"Profile selected and measured")
		var total := 0.
		var late := 0
		for ms in frames:
			total += ms
			if ms > 16.667: late += 1
		frames.sort()
		gpu.sort()
		print("TEST ",panel.TESTS[index]," fps %.1f frame p95 %.2f late %d GPU p50/p95 %.2f %.2f" % [100000./total,frames[94],late,gpu[49],gpu[94]])
		if index == 3 and "--capture" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/render-controls.png"))
		if index == 0:
			check(saved == [sun.shadow_enabled,sun.light_angular_distance,screen.map_environment.ssao_enabled,root.msaa_3d,Feel.values.density_fx,root.scaling_3d_scale,DisplayServer.window_get_vsync_mode(),Engine.max_fps],"Restored settings")
	if drag:
		root.gui_cancel_drag()
		await create_timer(.65).timeout
		tuning._panel.show()
	panel.choose(5)
	panel.pin.button_pressed = true
	tuning._panel.hide()
	check(root.msaa_3d==Viewport.MSAA_DISABLED and panel.overlay.visible,"Pinned trial")
	tuning._panel.show()
	tuning.pages.current_tab = 0
	check(root.msaa_3d==saved[3],"Leaving Performance restores settings")
	tuning.pages.current_tab = tuning.pages.get_tab_count()-1
	panel.pin.button_pressed = false
	panel.choose(5)
	tuning._panel.hide()
	check(root.msaa_3d==saved[3],"Hiding restores settings")
	app.queue_free()
	for i in 4: await process_frame
	quit(failures)
