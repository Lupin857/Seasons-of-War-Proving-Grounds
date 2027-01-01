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
	var view = screen.hover_preview.view
	var card: MeshInstance3D
	var seed_value := -1.
	for offer in screen.shop_sources.values():
		var candidate: MeshInstance3D = offer.mesh
		var value: float = candidate.get_instance_shader_parameter("wear_seed")
		print("Shop wear ",value)
		if value > seed_value:
			seed_value = value
			card = candidate
	var quad = screen.table._face_quad(card.global_transform)
	print("Selected ",seed_value," ",quad)
	paused = true
	view.present(card,Rect2(60,120,380,526),false)
	var stage = view._stage
	check(stage.stock.get_instance_shader_parameter("wear_seed")==seed_value,"Matching preview wear")
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for tag in ["clean","default","max","mask","scratches","smudges","edges"]:
		var diagnostic: bool = tag in ["mask","scratches","smudges","edges"]
		var gain := 2. if tag=="max" else 1.
		tuning._set_lighting({"light_wear":0. if tag=="clean" else gain,"light_scratch":0. if tag in ["smudges","edges"] else gain,"light_smudge_color":0. if tag in ["scratches","edges"] else gain,"light_pockmarks":0. if tag in ["scratches","edges"] else gain,"light_specks":0. if tag in ["scratches","edges"] else gain,"light_smudge":0. if tag in ["scratches","edges"] else gain,"light_edges":0. if tag in ["smudges","scratches"] else gain})
		tuning._diagnose(6 if diagnostic else 0)
		check(stage.stock.mesh == card.mesh,"Preview shares live worn geometry "+tag)
		stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for i in 4: await RenderingServer.frame_post_draw
		var img: Image = stage.get_texture().get_image()
		var path := ProjectSettings.globalize_path("res://../.playtest/wear-"+tag+".png")
		check(img.save_png(path)==OK,"Saved "+tag)
		if not diagnostic or tag=="mask": await _capture("board-"+tag)
	# Isolate the clear coat at identical poses on the same print.
	tuning._diagnose(0)
	tuning._set_lighting({"light_scratch":1., "light_smudge":1., "light_edges":1.})
	var strengths := []
	for angle in [0., -3., 3.]:
		stage.stock.rotation_degrees = Vector3(0.,0.,angle)
		var reference: Image
		for enabled in [0.,1.]:
			tuning._set_lighting({"light_micro":enabled})
			stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			for i in 5: await RenderingServer.frame_post_draw
			var frame: Image = stage.get_texture().get_image()
			if enabled == 0.:
				reference = frame
				continue
			var file := ProjectSettings.globalize_path("res://../.playtest/wear-angle-%d.png" % angle)
			check(frame.save_png(file)==OK,"Saved tilt sample")
			check(stage.stock.get_instance_shader_parameter("wear_seed")==seed_value,"Stable tilt seed")
			var diff := frame.compute_image_metrics(reference,false)
			print("Micro abrasion at ",angle," degrees ",diff)
			strengths.append(diff.mean)
	check(strengths.max()>strengths.min(),"Finish varies with reflection")
	paused = false
	app.queue_free()
	for i in 5: await process_frame
	if not failures: print("PASS: shop wear samples")
	quit(failures)


