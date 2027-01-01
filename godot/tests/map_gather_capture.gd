extends "res://tests/map_formation_battle_test.gd"

func run() -> void:
	seed(7239)
	var capture := "--capture" in OS.get_cmdline_user_args()
	var tag := "before" if "--before" in OS.get_cmdline_user_args() else "after"
	Motion.preview = {"animations":false,"battle_sounds":false}
	if not capture:
		root.mode = Window.MODE_FULLSCREEN
		await create_timer(.5).timeout
	await stage(Vector2i(1600,900) if capture else DisplayServer.screen_get_size(root.current_screen))
	screen.rules.state.players[0].sh = 2
	ring()
	await process_frame
	await process_frame
	var formation = screen.confirmation.formation
	for j in [0,0,1]:
		check(formation.model.attach("sh" if j==0 else "arm",j,-1),"Fixture attachment")
	formation._layout_extras()
	await create_timer(.5).timeout
	Motion.preview.animations = true
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var frames := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var draws := 0.
	var sheet := Image.create(1680,960,false,Image.FORMAT_RGB8)
	var land := Image.create(1440,620,false,Image.FORMAT_RGB8)
	var impacts := [54,58,62,68]
	var samples := [0,8,16,24,32,40,46,52,58,64,72,84]
	ring()
	var start := Time.get_ticks_usec()
	var last := start
	var tick := 0
	while tick<85 if capture else last-start<2200000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append((now-last)*.001)
		last = now
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		draws = maxf(draws,Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		if capture and tick in impacts:
			var view = screen.confirmation.playback
			var frame := root.get_texture().get_image()
			frame.convert(Image.FORMAT_RGB8)
			for seat in 2:
				var center := Vector2i(screen.table.cam.unproject_position(view.anchors[seat][0].origin))
				var crop := (center-Vector2i(180,155)).clamp(Vector2i.ZERO,frame.get_size()-Vector2i(360,310))
				land.blit_rect(frame,Rect2i(crop,Vector2i(360,310)),Vector2i(impacts.find(tick)*360,310*seat))
		if capture and tick in samples:
			var image := root.get_texture().get_image().get_region(Rect2i(212,2,1176,896))
			image.convert(Image.FORMAT_RGB8)
			image.resize(420,320,Image.INTERPOLATE_LANCZOS)
			var i := samples.find(tick)
			sheet.blit_rect(image,Rect2i(0,0,420,320),Vector2i(i%4*420,floori(i/4.)*320))
		tick+=1
	check(is_instance_valid(screen.confirmation.playback),"Battle opens")
	if capture:
		check(land.save_png(ProjectSettings.globalize_path("res://../.playtest/gather-landing.png"))==OK,"Landing saved")
		check(sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/gather-"+tag+".png"))==OK,"Sheet saved")
	frames.sort()
	gpu.sort()
	print("Gather ",tag," ",root.size," mode ",root.mode," frames ",tick," median/p95 ",frames[tick/2]," ",frames[ceili(.95*tick)-1]," GPU median ",gpu[tick/2]," peak draws ",draws," MiB ",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.)
	Motion.preview.clear()
	quit(failures)
