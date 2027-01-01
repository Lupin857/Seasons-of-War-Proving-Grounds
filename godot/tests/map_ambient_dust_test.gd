extends "res://tests/map_formation_battle_test.gd"

func run() -> void:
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
	tuning._set_lighting({"light_enabled":1.,"light_dust_amount":1.,"light_dust_opacity":.2,
		"light_dust_size":1.,"light_dust_speed":1.,"light_dust_cursor":1.,"light_dust_cards":1.})
	await create_timer(1.5).timeout
	var dust = screen.get_node_or_null("AmbientDust")
	if not check(is_instance_valid(dust) and dust.is_visible_in_tree(),"Passive dust is visible on Map"):
		quit(1)
		return
	var count: int = dust.multimesh.visible_instance_count
	print("Motes ",count)
	check(count>0 and count<=24,"Sparse default")
	var dir := ProjectSettings.globalize_path("res://../.playtest/")
	for key in ["normal","later","boost"]:
		if key == "boost":
			tuning._set_lighting({"light_dust_opacity":.85,"light_dust_size":2.5})
		await create_timer(.35).timeout
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(dir+"motes-"+key+".png")==OK,"Saved "+key)
	# Compare the same frozen board with the batch hidden, then advance only
	# its drift clock. No dependence on the frame rate of the running match.
	paused = true
	dust.hide()
	for f in 4: await RenderingServer.frame_post_draw
	var clean := root.get_texture().get_image()
	dust.show()
	var positions := []
	for t in [0.,1.]:
		if t > 0.:
			for step in 60: dust._process(1./60.)
		for f in 4: await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		var points := {}
		for y in range(0,shot.get_height(),3):
			for x in range(0,shot.get_width(),3):
				if shot.get_pixel(x,y).get_luminance()-clean.get_pixel(x,y).get_luminance()>.08:
					points[Vector2i(x,y)] = true
		positions.append(points)
		print("Visible mote samples at ",t,"s ",points.size())
		check(points.size()>4,"Dust visible in actual render")
	check(positions[0]!=positions[1],"Motes drift at rest")
	await _wake_sequence(dust,tuning,dir)
	_measure(dust,count)
	_measure(dust,dust.CAP)
	dust.multimesh.visible_instance_count = count
	paused = false
	tuning._diagnose(1)
	await process_frame
	check(not dust.visible,"Hide in lighting diagnostic")
	tuning._diagnose(0)
	tuning._sliders.light_dust_amount.value = 0.
	await process_frame
	check(not dust.visible,"Zero amount disables motes")
	check(not screen.board.card_airflow.is_connected(dust.card_pass),"No hidden card listener")
	tuning._sliders.light_dust_amount.value = 1.
	screen.render()
	for frame in 4: await process_frame
	check(dust==screen.get_node("AmbientDust") and dust.visible,"Redraw reuses dust")
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	for frame in 5: await process_frame
	check(dust.visible and dust.multimesh.visible_instance_count>0,"Dust survives resize")
	screen.hide()
	for frame in 2: await process_frame
	check(not dust.is_visible_in_tree(),"No dust outside game")
	app.queue_free()
	for frame in 4: await process_frame
	check(not is_instance_valid(dust),"Dust removed with match")
	quit(failures)

func _wake_sequence(dust,tuning,dir: String) -> void:
	# Stop passive drift. Test a short cursor stroke on the blue rug, then
	# replay it with a card. Only the sampled air can move the particle.
	tuning._set_lighting({"light_dust_speed":0.})
	var p := Vector2(290,952)
	var montage := Image.create(800,100,false,Image.FORMAT_RGB8)
	var cursor_travel := 0.
	for card in [false,true]:
		dust.positions[0] = p/Vector2(root.size)
		dust.velocities[0] = Vector2.ZERO
		dust._process(0.)
		var trail := PackedFloat32Array()
		for frame in range(181):
			if frame < 8:
				var a := p+Vector2(20.*frame-80.,0.)
				var b := a+Vector2(20.,0.)
				if card: screen.board.card_airflow.emit(a,b,Vector2(1200,0),64.)
				else: screen.hover_preview.view.wind.airflow.emit(a,b,Vector2(1200,0),120.)
			if not card and frame in [0,8,30,180]:
				for f in 4: await RenderingServer.frame_post_draw
				var image := root.get_texture().get_image()
				image.convert(Image.FORMAT_RGB8)
				montage.blit_rect(image,Rect2i(210,902,200,100),Vector2i(200*trail.size(),0))
				trail.append(dust.positions[0].x*root.size.x-p.x)
			dust._process(1./60.)
		var distance: float = dust.positions[0].x*root.size.x-p.x
		check(dust.velocities[0].length()<.01,"Air and mote both settle")
		if card:
			print("Card displacement ",distance)
			check(distance>cursor_travel*1.5,"Card wake exceeds cursor")
		else:
			print("Cursor displacements, px ",trail)
			check(trail[1]>0. and trail[2]>trail[1] and trail[3]>=trail[2],"Momentum, no snap back")
			cursor_travel = distance
			check(montage.save_png(dir+"motes-advected.png")==OK,"Saved wake sequence")
	tuning._set_lighting({"light_dust_speed":1.})

func _measure(dust,count: int) -> void:
	dust.multimesh.visible_instance_count = count
	var start := Time.get_ticks_usec()
	for frame in 120:
		var a := Vector2(100.+frame*10.,440.)
		dust._airflow(a,a+Vector2(10,0),Vector2(600,0),120.)
		dust.card_pass(a,a+Vector2(10,0),Vector2(600,0),64.)
		dust._process(1./60.)
	print(count," motes, CPU us/frame with both wakes ",(Time.get_ticks_usec()-start)/120.)
