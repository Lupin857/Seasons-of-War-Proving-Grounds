extends "res://tests/map_hand_test.gd"

func adjust(key: String, amount: int) -> void:
	var tuning = screen.hover_preview.tuning
	tuning._sliders[key].value = amount
	tuning._apply_camera()
	await process_frame
	await RenderingServer.frame_post_draw

func center(seat: int) -> float:
	return screen.hand_meshes[seat][0].rect.get_center().y

func shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/reach-"+tag+".png"))==OK,tag)

func _run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await create_timer(.6).timeout
	screen = app.map_screen
	screen.pending_ai = true
	preload("res://game_motion.gd").preview.animations = false
	var cam: Transform3D = screen.table.cam.global_transform
	var own := center(0)
	var rival := center(1)
	await shot("default")
	await adjust("hand_plan_self",-30)
	check(center(0)>own and is_equal_approx(center(1),rival),"Only local hand recedes")
	await adjust("hand_plan_rival",45)
	check(center(1)>rival and screen.hand_meshes[1][0].action=="","Hidden rival advances")
	check(screen.table.cam.global_transform.is_equal_approx(cam),"Fixed projection")
	for entry in screen.hand_meshes[0]: check(visible_point(entry.mesh)!=Vector2.ZERO,"Physical pick")
	await shot("adjusted")
	screen.shop_lab.start(screen,2)
	await process_frame
	own = center(0)
	await adjust("hand_shop_self",15)
	check(center(0)<own,"Local offers move")
	screen.rules.state.active = 1
	screen.render(true)
	await process_frame
	rival = center(1)
	await adjust("hand_shop_rival",20)
	check(center(1)<rival and screen.shop_sources[0].hidden,"Rival offers remain private")
	screen.shop_lab.restore(screen)
	screen.rules.state.phase = "draft"
	screen.rules.state.active = 0
	screen.rules.state.draft = ["Dew Collector","Scrap Dealer","Recruiter","Pipewalker"]
	screen.render(true)
	await process_frame
	own = center(0)
	await adjust("hand_draft",-20)
	check(center(0)>own and screen.hand_meshes[0].size()==4,"Shared draft offers move")
	app.queue_free()
	await process_frame
	if not failures: print("PASS: hand reach, privacy, picking, shop and draft")
	quit(failures)
