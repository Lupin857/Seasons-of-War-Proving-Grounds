extends "res://tests/map_formation_battle_test.gd"

# Run before and after with the same native render target and frozen fixture.
func run() -> void:
	seed(540314)
	var baseline := "--baseline" in OS.get_cmdline_user_args()
	var tag := "baseline" if baseline else "revision"
	root.size = DisplayServer.screen_get_size()
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	await create_timer(2.).timeout
	paused = true
	var tuning = screen.hover_preview.tuning
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var camera: Transform3D = screen.table.cam.global_transform
	var dir := ProjectSettings.globalize_path("res://../.playtest/shadows-"+tag+"-")
	for key in ["board","reverse","contact","off","cast"]:
		var cast := 0. if key in ["contact","off"] else 0.95
		var contact := 0. if key in ["off","cast"] else 1.
		tuning._set_lighting({"light_direction":-70. if key=="reverse" else -110.,"light_cast":cast,"light_contact":contact})
		for j in 25: await RenderingServer.frame_post_draw
		check(screen.table.cam.global_transform==camera,"Locked camera")
		check(is_equal_approx(screen.table.sun.shadow_opacity,cast),"Sun opacity")
		if key=="board":
			var frames := PackedFloat64Array()
			var gpu := PackedFloat64Array()
			var last := Time.get_ticks_usec()
			for j in 120:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				frames.append((now-last)*.001)
				last = now
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			frames.sort()
			gpu.sort()
			print(tag," ",root.size," median/p95 ",frames[59]," ",frames[113]," GPU ",gpu[59]," ",gpu[113]," draws ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," VRAM MiB ",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.)
		check(root.get_texture().get_image().save_png(dir+key+".png")==OK,"Saved "+key)
	paused = false
	app.queue_free()
	for i in 6: await process_frame
	quit(failures)
