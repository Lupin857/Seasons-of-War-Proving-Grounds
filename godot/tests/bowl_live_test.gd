extends "res://tests/map_formation_battle_test.gd"

const DIR := "res://../.playtest/"
func measure(tag: String) -> void:
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var gpu := PackedFloat64Array()
	var times := PackedFloat64Array()
	var t := Time.get_ticks_usec()
	for i in 80:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i>=20:
			times.append((now-t)/1000.)
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		t = now
	RenderingServer.viewport_set_measure_render_time(vp,false)
	gpu.sort()
	times.sort()
	print(tag," viewport ",root.size," mode ",root.mode," frame ms ",times[29]," p95 ",times[56]," GPU ",gpu[29]," p95 ",gpu[56])

func run() -> void:
	for size_px in [Vector2i(1920,1080),Vector2i(3440,1440)]:
		await capture(size_px)
	if not failures: print("PASS: live bowl")
	quit(failures)

func capture(size_px: Vector2i) -> void:
	seed(540314)
	root.size = size_px
	root.content_scale_size = size_px
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	await create_timer(2.).timeout
	paused = true
	var cam: Camera3D = screen.table.cam
	var bowls: Dictionary = screen.tabletop.bowls
	check(bowls[0].mesh == bowls[1].mesh,"Shared bowl mesh")
	check(bowls[0].material_override != bowls[1].material_override,"Independent coin shadows")
	check(bowls[0].mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] != null,"Turned wall UVs")
	if size_px.x==3440: await measure("live")
	var shot := root.get_texture().get_image()
	shot.convert(Image.FORMAT_RGB8)
	check(shot.save_png(ProjectSettings.globalize_path(DIR+"live-bowl-%d.png"%size_px.x))==OK,"Saved board")
	var crops := 320 if size_px.x==3440 else 240
	var pair := Image.create(crops*2,crops,false,Image.FORMAT_RGB8)
	for seat in 2:
		var bowl = bowls[seat]
		var center := Vector2i(cam.unproject_position(bowl.global_position + bowl.global_basis*Vector3.UP*.24))
		var dim := Vector2i(crops,crops)
		var corner := (center-dim/2).clamp(Vector2i.ZERO,shot.get_size()-dim)
		pair.blit_rect(shot,Rect2i(corner,dim),Vector2i(crops*seat,0))
	check(pair.save_png(ProjectSettings.globalize_path(DIR+"live-pair-%d.png"%size_px.x))==OK,"Saved bowls")
	if size_px.x==3440: await exercise(bowls)
	paused = false
	app.queue_free()
	for f in 5: await process_frame

func exercise(bowls: Dictionary) -> void:
	var t = screen.hover_preview.tuning
	var direction: float = t.lighting.light_direction
	t._set_lighting({"light_direction":fposmod(direction+360.,360.)-180.})
	for f in 8: await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	check(frame.save_png(ProjectSettings.globalize_path(DIR+"live-bowl-reverse.png"))==OK,"Reverse light")
	var old_motion := Motion.preview.duplicate()
	Motion.preview.animations = true
	for seat in 2:
		var bowl = bowls[seat]
		var badge: Button = screen.base_badges[seat]
		check(badge.mouse_filter!=Control.MOUSE_FILTER_IGNORE,"Bowl picking enabled")
		var home: Vector3 = bowl.position
		paused = false
		var point := badge.get_global_rect().get_center()
		mouse(point,false)
		mouse(point,true,true)
		mouse(point,false,true)
		paused = true
		check(not bowl.pile.resting,"Shake wakes pile")
		for tick in 480:
			bowl._process(1./120.)
			if tick%30==0: await RenderingServer.frame_post_draw
		check(bowl.position.is_equal_approx(home),"Shake returns home")
		var amount: int = screen.rules.state.players[seat].water
		var frames := Image.create(1280,320,false,Image.FORMAT_RGB8)
		var crop := Rect2i(Vector2i(point)-Vector2i(160,160),Vector2i(320,320))
		crop.position = crop.position.clamp(Vector2i.ZERO,root.size-crop.size)
		paused = false
		mouse(point,true,true)
		var end := point-Vector2(0.,badge.size.y*(.35 if seat==0 else .72))
		mouse(end,true)
		paused = true
		for tick in 110:
			bowl._process(1./120.)
			if tick == 4:
				check(bowl.position.y>home.y,"Real drag lifts bowl")
				paused = false
				mouse(end,false,true)
				paused = true
			if tick in [4,12,21,109]:
				await RenderingServer.frame_post_draw
				var shot := root.get_texture().get_image()
				shot.convert(Image.FORMAT_RGB8)
				frames.blit_rect(shot,crop,Vector2i(320*[4,12,21,109].find(tick),0))
		check(frames.save_png(ProjectSettings.globalize_path(DIR+"bowl-motion-%d.png"%seat))==OK,"Drag sequence")
		check(bowl.position.is_equal_approx(home) and bowl._shake_left==0. and screen.rules.state.players[seat].water==amount,"Returns home without spending")
		for scale_factor in [.70,1.,1.25]:
			bowl.display(0,false)
			bowl.resize_coins(scale_factor)
			bowl.display(28,true)
			var max_reach := 0.
			for tick in 960:
				bowl._process(1./120.)
				for c in bowl.pile.coins:
					max_reach = maxf(max_reach,c.pos.length()+bowl.pile.coin_radius)
			check(max_reach<.413 and bowl.pile.resting and bowl.tokens.size()==28,"Coin reach and count")
			print("seat ",seat," size ",scale_factor," max reach ",max_reach)
	Motion.preview = old_motion


