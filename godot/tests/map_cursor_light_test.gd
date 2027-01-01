extends "res://tests/map_formation_battle_test.gd"

func sample(point: Vector2) -> Image:
	screen.lighting.reflect_cursor(point,Vector2(root.size))
	screen.table_bell.button.sync_cursor()
	for i in 6: await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	shot.convert(Image.FORMAT_RGB8)
	return shot

func change(a: Image,b: Image,center: Vector2) -> float:
	var delta := 0.
	for y in range(-38,38):
		for x in range(-38,38):
			var p := Vector2i(center)+Vector2i(x,y)
			delta += absf(a.get_pixelv(p).get_luminance()-b.get_pixelv(p).get_luminance())
	return delta*255./(76.*76.)

func run() -> void:
	seed(472391)
	root.size = Vector2i(1920,1080)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var tuning = screen.hover_preview.tuning
	tuning._sliders.bell_size.value = 155
	tuning._set_lighting({"light_enabled":1.,"light_cursor_strength":1.,"light_cursor_radius":530.,
		"light_cursor_cards":.15,"light_motion":0.,"light_dust_amount":0.})
	var mesh = screen.board.place_card(Rect2(864,300,192,250),Backs.UNIT,1.0)
	var test_mesh = screen.board.place_card(Rect2(330,100,192,250),Backs.UNIT,1.0)
	await create_timer(1.8).timeout
	paused = true
	screen.notification(Node.NOTIFICATION_WM_MOUSE_ENTER)
	var button = screen.table_bell.button
	var bell: Vector2 = button.global_position + button._stage_rect().get_center()
	var bowl: Vector2 = screen.tabletop.bowl_areas[0].get_center()
	var card: Vector2 = screen.table.cam.unproject_position(mesh.global_position)
	var idle := await sample(Vector2(-1,-1))
	for light in [screen.lighting.cursor_metal,screen.lighting.cursor_cards,screen.lighting.cursor_hand,button.cursor_lamp]:
		check(not light.visible and not light.shadow_enabled,"Shadowless and disabled outside the window")
	var other: Vector2 = screen.tabletop.bowl_areas[1].get_center()
	var distant: Vector2 = screen.table.cam.unproject_position(test_mesh.global_position)
	check(change(idle,await sample(distant),distant)>.025,"Distant card responds to local pointer")
	var paper := Vector2(667,300)
	print("Bare paper ",change(idle,await sample(paper),paper))
	check(change(idle,await sample(paper),paper)<.02,"Paper unchanged")
	var hand: Vector2 = screen.table.cam.unproject_position(screen.hand_meshes[0][0].mesh.global_position)
	# Sample the exposed art, clear of the adjacent order's animated gold rim.
	hand.x -= 48.
	var first := await sample(hand)
	var lift := change(idle,first,hand)
	var drift := change(first,await sample(hand),hand)
	print("Held stationary change ",drift)
	check(drift<.05,"Stable hand reflection away from animated border")
	print("Raised hand ",lift)
	check(lift>.01 and lift<10.,"Faint light on hand")
	var edge := await sample(bowl-Vector2(205,0))
	print("Glint past old radius ",change(idle,edge,bowl))
	check(change(idle,edge,bowl)>.02,"Metal catches light beyond the old screen radius")
	var sheet := Image.create(720,900,false,Image.FORMAT_RGB8)
	var row := 0
	for center: Vector2 in [bell,bowl,other,card,hand]:
		var left := await sample(center-Vector2(56,0))
		var near := await sample(center)
		var right := await sample(center+Vector2(56,0))
		if center==hand:
			var dark := await sample(Vector2(-1,-1))
			print("Off drift ",change(idle,dark,hand)," hand against fresh dark ",change(dark,near,hand)," repeated ",change(near,await sample(hand),hand))
			check(change(dark,near,hand)<10.,"No wash after F6")
		var intensity := change(idle,near,center)
		var sweep := change(left,right,center)
		print("Cursor ",center," mean change ",intensity," sweep ",sweep)
		check(intensity > .025 and sweep > .01,"Local reflection follows the pointer")
		var images := [idle,left,near,right]
		for i in 4:
			sheet.blit_rect(images[i],Rect2i(Vector2i(center)-Vector2i(90,90),Vector2i(180,180)),Vector2i(i*180,row*180))
		row += 1
		if center == bell:
			print("Distant card delta ",change(idle,near,card))
			check(change(idle,near,card)<.02,"Distant card unchanged")
			var still := await sample(center+Vector2(56,0))
			check(change(right,still,bell)<.02,"Stationary pointer keeps its reflection")
			tuning._sliders.light_cursor_strength.value = 2.
			check(button.stage.render_target_update_mode == SubViewport.UPDATE_ONCE,"Strength change refreshes cached stage")
			var bright := await sample(center+Vector2(56,0))
			check(change(still,bright,bell)>.025,"Stationary pointer responds to strength")
			tuning._sliders.light_cursor_strength.value = 1.
			screen.notification(Node.NOTIFICATION_WM_MOUSE_EXIT)
			var cleared := await sample(center)
			check(change(idle,cleared,bell)<.02,"Cached bell clears on window exit even with stale coordinates")
			screen.notification(Node.NOTIFICATION_WM_MOUSE_ENTER)
	check(sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/cursor-light.png"))==OK,"Saved cursor sweep")
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	for active in [false,true]:
		var times := []
		var gpu := []
		for frame in 72:
			var start := Time.get_ticks_usec()
			var point := bell + Vector2(100.*sin(frame*.1),0) if active else Vector2(-1,-1)
			screen.lighting.reflect_cursor(point,Vector2(root.size))
			button.sync_cursor()
			await RenderingServer.frame_post_draw
			if frame>=12:
				times.append((Time.get_ticks_usec()-start)/1000.)
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		times.sort()
		gpu.sort()
		print("Sweeping ",active," median/p95 ",times[29]," ",times[56]," GPU ",gpu[29]," draws ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," MiB ",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.)
	RenderingServer.viewport_set_measure_render_time(vp,false)
	tuning._sliders.light_cursor_cards.value = 0.
	check(change(idle,await sample(card),card)<.02,"Card gain zero")
	tuning._sliders.light_cursor_strength.value = 0.
	check(change(idle,await sample(bell),bell)<.02,"Global strength zero")
	tuning._sliders.light_cursor_strength.value = 1.
	for mode in range(1,7):
		tuning._diagnose(mode)
		screen.lighting.reflect_cursor(card,Vector2(root.size))
		check(not screen.lighting.cursor_metal.visible,"Disabled in diagnostic %d" % mode)
	paused = false
	app.queue_free()
	for i in 5: await process_frame
	quit(failures)
