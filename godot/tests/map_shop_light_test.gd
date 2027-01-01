extends "res://tests/map_standards_test.gd"

func run() -> void:
	Motion.preview.animations = true
	root.size = Vector2i(1920,1080)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	await create_timer(.7).timeout
	var state = screen.rules.state
	state.active = 0
	state.phase = "resolve"
	for stack in state.board.stacks: stack.clear()
	for seat in 2:
		state.board.stacks[3+seat].append({"action":"Shop","seat":seat,"at":3+seat})
	screen.render()
	await process_frame
	check(screen.rules.reveal(3),"Reveal Shop")
	screen.render()
	await create_timer(2.).timeout
	check(screen.merchant.can_finish(screen),"Shop settled")
	var tuning = screen.hover_preview.tuning
	for key in ["light_glint","light_glint_width","light_glint_x","light_glint_y"]:
		check(tuning._sliders[key].value == tuning.lighting[key],"F6 loaded "+key)
	var tray = screen.merchant.group.get_node("MerchantTray")
	var pose: Transform3D = tray.global_transform
	var camera: Transform3D = screen.table.cam.global_transform
	paused = true
	for tag in ["original","low","restored","brass"]:
		match tag:
			"original": tuning._sliders.light_enabled.value = 0
			"low": tuning._low_sun()
			"restored": tuning._light_preset(false,false)
			"brass": tuning._light_preset(false)
		for i in 4: await process_frame
		check(tray.global_transform == pose and screen.table.cam.global_transform == camera,"Identical shop pose")
		check(screen.merchant.tray_floor > screen.board.standard_clearance(),"Tray above standards")
		check(is_equal_approx(screen.table.sun.light_energy,1.02 if tag=="low" else .76),"Sun energy "+tag)
		if tag != "original": check((tuning.lighting.light_glint > 0) == (tag == "brass"),"Reflection preset "+tag)
		await _capture("shop-"+tag)
	tuning._set_lighting(tuning.daylight_settings("Open tent"))
	for level in [0,1,2]:
		tuning._set_depth(level)
		for i in 5: await RenderingServer.frame_post_draw
		check(tray.global_transform == pose and screen.table.cam.global_transform == camera,"Same tray for parallax")
		await _capture("depth-"+str(level))
	paused = false
	root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	await process_frame
	screen.render(true)
	await create_timer(.6).timeout
	check(screen.merchant.tray_floor > screen.board.standard_clearance(),"Ultrawide clearance")
	await _capture("shop-wide")
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: same-scene shop lighting comparison")
	quit(failures)
