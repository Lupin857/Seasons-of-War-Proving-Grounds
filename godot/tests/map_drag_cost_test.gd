extends "res://tests/map_hand_test.gd"

func sweep(label:String) -> void:
	var frames := []
	var errors := []
	var first := Time.get_ticks_usec()
	var last := first
	var card = screen.drag_mesh
	var table = screen.table
	for i in 110:
		await process_frame
		var elapsed := (Time.get_ticks_usec()-first)*.000001
		var pos := Vector2(root.size)*Vector2(.50+.32*sin(elapsed*3.),.53+.06*cos(elapsed*3.))
		mouse(pos,true,true)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i>9:
			frames.append((now-last)/1000.)
			errors.append(pos.distance_to(table.cam.unproject_position(card.to_global(table.anchor))))
		last = now
	frames.sort()
	errors.sort()
	print("DRAG ",label," ",root.size," median/p95 ms %.2f %.2f grip distance px median/p95 %.2f %.2f"%[frames[50],frames[95],errors[50],errors[95]])

func _run() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for extent in [Vector2i(1280,720),Vector2i(3440,1440)]:
		root.size = extent
		root.content_scale_size = extent
		var app = Lab.instantiate()
		root.add_child(app)
		await process_frame
		await process_frame
		screen = app.map_screen
		screen.pending_ai = true
		await create_timer(1.).timeout
		var card = screen.hand_meshes[0][0].mesh
		var start := visible_point(card)
		mouse(start,false,true)
		mouse(start,true)
		mouse(start+Vector2.UP*30,true,true)
		await create_timer(.45).timeout
		if screen.drag_mesh != card:
			printerr("FAIL: actual drag did not start")
			quit(1)
			return
		await sweep("default")
		if extent.x > 3000:
			var tuning = screen.hover_preview.tuning
			tuning._sliders.light_msaa.value = 1
			check(root.msaa_3d==Viewport.MSAA_2X,"F6 2x MSAA")
			await sweep("2x MSAA")
			tuning._sliders.light_msaa.value = 2
			check(root.msaa_3d==Viewport.MSAA_4X,"F6 4x MSAA")
		var previous := Feel.values.duplicate()
		Feel.values.inertia = 0.
		Feel.values.magnet = 0.
		await sweep("direct")
		Feel.values = previous
		root.gui_cancel_drag()
		await create_timer(.65).timeout
		app.queue_free()
		for i in 5: await process_frame
	quit(failures)

