extends "res://tests/bowl_live_test.gd"

# Real-time Forward+ only. Keep GPU readback outside the timed gestures.
var rigid := "--rigid" in OS.get_cmdline_user_args()
var label := "rigid" if rigid else "old"
var homes: Array[Transform3D] = []
var click_only := "--click" in OS.get_cmdline_user_args()
var burst := "--burst" in OS.get_cmdline_user_args()

func run() -> void:
	seed(540314)
	root.mode = Window.MODE_FULLSCREEN
	await create_timer(.6).timeout
	var native := DisplayServer.screen_get_size(root.current_screen)
	print("BOWL ",label," native ",native," mode ",root.mode," size ",root.size," focus ",root.has_focus())
	if not check(root.mode == Window.MODE_FULLSCREEN and root.size == native,"Native fullscreen"):
		quit(1)
		return
	root.content_scale_size = native
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	await create_timer(2.).timeout
	var t = screen.hover_preview.tuning
	var direction: float = t.lighting.light_direction
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	for angle in ([] if click_only else [direction, fposmod(direction+360.,360.)-180.]):
		t._set_lighting({"light_direction":angle})
		for amount in [5,28]:
			await _prepare(amount)
			await _sample(amount,angle)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),false)
	t._set_lighting({"light_direction":direction})
	await _prepare(5)
	await _strip()
	app.queue_free()
	for f in 4: await process_frame
	if not failures: print("PASS: bowl benchmark ",label)
	quit(failures)

func _prepare(amount: int) -> void:
	homes.clear()
	for seat in 2:
		screen.rules.state.players[seat].water = amount
		var bowl = screen.tabletop.bowls[seat]
		bowl.pile.cfg.bowl_rigid = int(rigid)
		bowl.pile.reset()
		bowl.display(amount,false)
	screen.render()
	await create_timer(.45).timeout
	for seat in 2:
		var bowl = screen.tabletop.bowls[seat]
		bowl.pile.cfg.bowl_rigid = int(rigid)
		homes.append(bowl.transform)
		check(bowl.tokens.size()==amount,"Initial count")

func _gesture(seat: int, step: int) -> void:
	var badge: Button = screen.base_badges[seat]
	var point := badge.get_global_rect().get_center()
	var dx := Vector2.RIGHT*badge.size.x*.34
	match step:
		0:
			mouse(point,false)
			mouse(point,true,true)
			mouse(point+dx,true)
		1:
			check(not screen.tabletop.bowls[seat].transform.is_equal_approx(homes[seat]),"Drag moved bowl %d"%seat)
			mouse(point-dx,true)
		2: mouse(point-dx,false,true)

func _active(b) -> bool:
	return b.has_method("rigid_active") and b.rigid_active()

func _settle(amount: int) -> void:
	var stop := Engine.get_physics_frames()+roundi(3.8*Engine.physics_ticks_per_second)
	for seat in 2:
		var b = screen.tabletop.bowls[seat]
		while (_active(b) or not b.pile.resting or not b.transform.is_equal_approx(homes[seat])) and Engine.get_physics_frames()<stop:
			await process_frame
		check(b.transform.is_equal_approx(homes[seat]) and b.pile.resting and not _active(b),"Settled at home %d"%seat)
		check(b.tokens.size()==amount and b.pile.coins.size()==amount and b.pile.target==amount and screen.rules.state.players[seat].water==amount,"No loss seat %d"%seat)

func _stats(values: PackedFloat64Array) -> String:
	values.sort()
	return "%.3f/%.3f"%[values[ceili(values.size()*.5)-1],values[ceili(values.size()*.95)-1]]

func _sample(amount: int, angle: float) -> void:
	var frames := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var physics := PackedFloat64Array()
	var draws := PackedFloat64Array()
	var vp := root.get_viewport_rid()
	var peak := 0.
	var peak_turn := 0.
	var peak_y := 0.
	await RenderingServer.frame_post_draw
	var previous := Time.get_ticks_usec()
	for cycle in 4:
		var start := previous
		var step := 0
		var saw_rigid := false
		var bowl = screen.tabletop.bowls[cycle%2]
		while previous-start < 800000 or step<3:
			if step<3 and previous-start >= [0,100000,160000][step]:
				_gesture(cycle%2,step)
				step += 1
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			frames.append((now-previous)/1000.)
			previous = now
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.)
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			peak = maxf(peak,Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.)
			saw_rigid = saw_rigid or _active(bowl)
			for token: MeshInstance3D in bowl.tokens:
				peak_y = maxf(peak_y,token.position.y)
				peak_turn = maxf(peak_turn,token.basis.y.angle_to(Vector3.UP))
		check(saw_rigid==rigid,"Expected solver in gesture %d"%cycle)
	print("BOWL peak tilt deg ",rad_to_deg(peak_turn)," peak center Y local ",peak_y)
	print("BOWL ",label," coins/seat ",amount," light ",angle," frames ",frames.size()," median/p95 ms frame ",_stats(frames)," physics monitor ",_stats(physics)," GPU ",_stats(gpu)," draws ",_stats(draws)," peak VRAM MiB ",peak)
	await _settle(amount)

func _strip() -> void:
	var cells := [0,110,180,260,390]
	var side := roundi(260.*root.size.y/1080.)
	var dim := Vector2i(side,side)
	var sheet := Image.create(side*6,side*2,false,Image.FORMAT_RGB8)
	for seat in 2:
		var badge: Button = screen.base_badges[seat]
		var corner := Vector2i(badge.get_global_rect().get_center())-dim/2
		var crop := Rect2i(corner.clamp(Vector2i.ZERO,root.size-dim),dim)
		var start := Time.get_ticks_msec()
		if click_only:
			var center := badge.get_global_rect().get_center()
			mouse(center,false)
			mouse(center,true,true)
			mouse(center,false,true)
			check(_active(screen.tabletop.bowls[seat])==rigid,"Click solver")
		var step := 0
		var column := 0
		var timestamps := []
		while column<6:
			if not click_only and step<3 and Time.get_ticks_msec()-start >= [0,100,160][step]:
				_gesture(seat,step)
				step += 1
			await RenderingServer.frame_post_draw
			if column==5:
				await _settle(5)
				await RenderingServer.frame_post_draw
			elif click_only:
				if step < [0,3,6,10,16][column]:
					step += 1
					if burst and step in [4,10]:
						var b = screen.tabletop.bowls[seat]
						var speed: Vector3 = b._speed
						var at := badge.get_global_rect().get_center()
						mouse(at,true,true)
						mouse(at,false,true)
						check(speed != b._speed and b._speed.length() <= b.pile.cfg.bowl_click_cap+.001,"Repeated click changes bounded velocity")
					continue
			elif Time.get_ticks_msec()-start < cells[column]: continue
			timestamps.append(Time.get_ticks_msec()-start)
			var shot := root.get_texture().get_image()
			shot.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(shot,crop,Vector2i(column*side,seat*side))
			column += 1
		print("BOWL strip seat ",seat," ms ",timestamps)
	var prefix := "bowl-click-" if click_only else "bowl-ab-"
	if burst: prefix = "bowl-burst-"
	check(sheet.save_png(ProjectSettings.globalize_path(DIR+prefix+label+".png"))==OK,"Bowl motion strip")
