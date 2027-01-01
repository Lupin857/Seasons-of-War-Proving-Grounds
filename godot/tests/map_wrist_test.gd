extends "res://tests/bowl_live_test.gd"

func run() -> void:
	seed(540314)
	root.size = Vector2i(1920,1080)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	await create_timer(1.8).timeout
	paused = true
	var baseline := "--baseline" in OS.get_cmdline_user_args()
	var tag := "before" if baseline else "after"
	var sheet := Image.create(1440,480,false,Image.FORMAT_RGB8)
	var ticks := [11,18,27,37,49,390]
	var max_tilt := 0.
	var max_turn := 0.
	for seat in 2:
		var b = screen.tabletop.bowls[seat]
		var home: Transform3D = b.transform
		var count: int = screen.rules.state.players[seat].water
		var badge: Button = screen.base_badges[seat]
		var point := badge.get_global_rect().get_center()
		var dx := Vector2.RIGHT*badge.size.x*.34
		var crop := Rect2i(Vector2i(point)-Vector2i(120,120),Vector2i(240,240))
		crop.position = crop.position.clamp(Vector2i.ZERO,root.size-crop.size)
		for tick in 391:
			if tick in [0,12,19]:
				paused = false
				if tick==0:
					mouse(point,false)
					mouse(point,true,true)
					mouse(point+dx,true)
				if tick==12: mouse(point-dx,true)
				if tick==19: mouse(point-dx,false,true)
				paused = true
			b._process(1./120.)
			max_tilt = maxf(max_tilt,rad_to_deg(b.basis.y.angle_to(Vector3.UP)))
			for coin in b.pile.coins: max_turn = maxf(max_turn,absf(coin.tilt))
			if tick in ticks:
				await RenderingServer.frame_post_draw
				var shot := root.get_texture().get_image()
				shot.convert(Image.FORMAT_RGB8)
				sheet.blit_rect(shot,crop,Vector2i(ticks.find(tick),seat)*240)
		check(b.transform.is_equal_approx(home) and b.pile.resting and screen.rules.state.players[seat].water==count,"Returns home with water intact %s %s %s"%[seat,b.transform.is_equal_approx(home),b.pile.resting])
	print(tag," lateral tilt degrees ",max_tilt," turn radians ",max_turn)
	check(sheet.save_png(ProjectSettings.globalize_path(DIR+"wrist-"+tag+".png"))==OK,"Wrist strip")
	if not baseline: check(max_tilt>2. and max_turn>PI*.5,"Side flick lifts and turns an exposed coin")
	await measure(tag)
	paused = false
	app.queue_free()
	for f in 4: await process_frame
	quit(failures)

