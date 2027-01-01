extends "res://tests/map_standards_test.gd"

# Keep the camera, every card and the canopy still during the paper comparison.
func run() -> void:
	root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var tuning = screen.hover_preview.tuning
	tuning._set_lighting(tuning.daylight_settings("Open tent"))
	await create_timer(1.4).timeout
	paused = true
	var sheet: SubViewport = screen.tabletop.sheet
	var ink = sheet.get_child(0)
	var original: Texture2D = preload("res://art/map/table/parchment.png")
	var folder := ProjectSettings.globalize_path("res://../.playtest/")
	var edited: Texture2D = ink.data.paper
	if not edited or edited.get_size()!=original.get_size():
		printerr("FAIL: missing or mismatched edited source")
		quit(1)
		return
	var sun: Transform3D = screen.table.sun.global_transform
	var wood: ShaderMaterial = screen.tabletop.layers[screen.tabletop.materials.wood]
	var sheen: float = wood.get_shader_parameter("sheen_strength")
	tuning._set_depth(0.)
	for tag in ["original","warm","matte","walnut","depth"]:
		if tag=="matte": wood.set_shader_parameter("sheen_strength",0.)
		if tag=="walnut":
			wood.set_shader_parameter("sheen_strength",sheen)
			tuning._set_lighting({"light_wood_finish":1.})
		if tag=="depth": tuning._set_depth(1.)
		ink.data.paper = original if tag=="original" else edited
		ink.queue_redraw()
		sheet.render_target_update_mode = SubViewport.UPDATE_ONCE
		for i in 6: await RenderingServer.frame_post_draw
		check(screen.table.sun.global_transform==sun,"Identical sun")
		var frame := root.get_texture().get_image()
		check(frame.save_png(folder+"paper-"+tag+".png")==OK,"Saved "+tag)
		for x in [95,3300,580]:
			var avg := Color.BLACK
			for y in range(100,1300,4):
				for k in 30: avg += frame.get_pixel(x+k,y)/9000.
			print(tag," ",x," ",avg.to_html(false))
		frame.resize(1120,469,Image.INTERPOLATE_LANCZOS)
		frame.save_png(folder+"paper-"+tag+"-small.png")
	paused = false
	app.queue_free()
	for i in 4: await process_frame
	if not failures: print("PASS paper comparison")
	quit(failures)
