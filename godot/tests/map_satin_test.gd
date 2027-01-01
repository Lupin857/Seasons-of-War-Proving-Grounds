extends "res://tests/map_formation_battle_test.gd"

func brightness(image: Image, center: Vector2i) -> float:
	var total := 0.
	for y in range(-50,50,2):
		for x in range(-45,45,2):
			total += image.get_pixel(center.x+x,center.y+y).get_luminance()
	return total/2250.

func difference(a: Image,b: Image,region: Rect2i) -> float:
	var diff := 0.
	for y in range(region.position.y,region.end.y):
		for x in range(region.position.x,region.end.x):
			diff += absf(a.get_pixel(x,y).get_luminance()-b.get_pixel(x,y).get_luminance())*255.
	return diff/region.get_area()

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
	await create_timer(1.5).timeout
	var view = screen.hover_preview.view
	var cards := []
	for x in [480,960,1440]:
		var mesh = screen.board.place_card(Rect2(x-96,300,192,250),Backs.UNIT,1.0)
		cards.append(mesh)
	var print_card: MeshInstance3D = screen.hand_meshes[0][0].mesh
	view.present(print_card,Rect2(764,552,392,504),false)
	view.set_pointer(Vector2(.3,.2))
	await create_timer(.8).timeout
	paused = true
	var tuning = screen.hover_preview.tuning
	var defaults: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://map/tabletop_defaults.json"))
	for key in defaults.Lighting:
		check(is_equal_approx(tuning.lighting[key],defaults.Lighting[key]),"Loaded Lighting "+key)
	if "--linen" in OS.get_cmdline_user_args():
		tuning._set_lighting({"light_enabled":1.,"light_window_mix":1.,"light_dust_amount":0.})
		var mats := [cards[1].get_active_material(0),print_card.get_active_material(0),view._stage.stock.get_active_material(0)]
		for mat in mats:
			check(mat.get_shader_parameter("linen")==preload("res://linen_stock.gd").normal_map(),"Shared linen texture")
		var montage := Image.create(1200,700,false,Image.FORMAT_RGB8)
		var center := Vector2i(screen.table.cam.unproject_position(cards[1].global_position))
		var close := Rect2i(800,600,320,400)
		var far := Rect2i(center-Vector2i(48,60),Vector2i(96,120))
		var baseline: Image
		var standard: Image
		var inputs := [Vector3(0,0,1),Vector3(1.05,0,1),Vector3(0,1,1),Vector3(1.05,1,1),Vector3(1.05,1,.5),Vector3(1.05,1,1.75)]
		for i in inputs.size():
			var setting: Vector3 = inputs[i]
			tuning._sliders.light_card_normal.value = setting.x
			tuning._sliders.light_card_distance.value = setting.y
			tuning._sliders.light_linen_tightness.value = setting.z
			for f in 6: await RenderingServer.frame_post_draw
			var sample := root.get_texture().get_image()
			sample.convert(Image.FORMAT_RGB8)
			if i == 0:
				baseline = sample
				continue
			var near_diff := difference(sample,baseline,close)
			var far_diff := difference(sample,baseline,far)
			print("Linen ",setting," preview ",near_diff," board ",far_diff)
			if i == 1: check(near_diff > .35 and far_diff < .1,"Close grain affects preview independently")
			if i == 2: check(far_diff > .02 and near_diff < .1,"Distant grain affects board independently")
			if i < 3: continue
			if i == 3: standard = sample
			else: check(difference(sample,standard,close) > .2,"Thread pitch changes the preview")
			var column := [1,0,2][i-3] as int
			montage.blit_rect(sample,Rect2i(760,550,400,520),Vector2i(column*400,0))
			montage.blit_rect(sample,Rect2i(center-Vector2i(90,90),Vector2i(180,180)),Vector2i(column*400+110,520))
		check(montage.save_png(ProjectSettings.globalize_path("res://../.playtest/linen-check.png"))==OK,"Linen capture")
		paused = false
		app.queue_free()
		for f in 4: await process_frame
		quit(failures)
		return
	var slider = tuning._sliders.light_window_rest
	var saved: float = slider.value
	check(is_equal_approx(saved,tuning.lighting.light_window_rest),"F6 reflects saved setting")
	# Keep the comparison useful even if the last playtest disabled reflections.
	tuning._set_lighting({"light_enabled":1., "light_window_mix":1., "light_window_power":1.1,
		"light_card_gloss":1.15, "light_window_width":1.5, "light_window_gaps":1.1,
		"light_window_offset":.05, "light_window_angle":0.})
	RenderingServer.global_shader_parameter_set("oasis_satin",1.5)
	check(view._stage.stock.get_instance_shader_parameter("held_satin") == 1.,"Preview gets full satin")
	var sheet := Image.create(1200,520,false,Image.FORMAT_RGB8)
	var preview_level := 0.
	for mode in 2:
		if mode:
			for card in cards:
				card.rotate_z(.14)
				card.set_instance_shader_parameter("held_satin",1.)
		slider.value = saved
		for f in 8: await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		if not mode:
			sheet.blit_rect(image,Rect2i(760,550,400,520),Vector2i(800,0))
		var values := []
		for i in 3:
			var center := Vector2i(screen.table.cam.unproject_position(cards[i].global_position))
			values.append(brightness(image,center))
			sheet.blit_rect(image,Rect2i(center-Vector2i(130,130),Vector2i(260,260)),Vector2i(i*260,mode*260))
		print("Held ",mode," saved ",saved," left/center/right ",values)
		check(values.max()-values.min()<.03,"Comparable finish across the board")
		var mid := Vector2i(screen.table.cam.unproject_position(cards[1].global_position))
		preview_level = brightness(image,Vector2i(960,730))
		var levels := []
		for strength in [0.,2.]:
			slider.value = strength
			for f in 8: await RenderingServer.frame_post_draw
			var sample := root.get_texture().get_image()
			levels.append(brightness(sample,mid))
			check(absf(brightness(sample,Vector2i(960,730))-preview_level)<.003,"Stable preview")
		print("Rest slider endpoints ",levels)
		if mode:
			check(absf(levels[0]-levels[1])<.003,"Stable held finish")
		else:
			check(levels[1]-levels[0]>.025,"Resting strength changes flat stock")
	slider.value = saved
	check(sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/satin-scene.png"))==OK,"Capture")
	var sweep_sheet := Image.create(1320,560,false,Image.FORMAT_RGB8)
	for i in 3:
		view.set_pointer(Vector2(i-1,0))
		for tick in 24: view._process(1./60.)
		var travel: Vector3 = view._stage.stock.get_instance_shader_parameter("preview_satin")
		var slope: Vector2 = view._effect.get_shader_parameter("shadow_slope")
		check(absf(travel.x-float(i-1))<.01,"Satin tracks pointer across print")
		check(absf(slope.x + sin(view._tilt.x))<.001,"Shadow follows horizontal tilt")
		for f in 6: await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		sweep_sheet.blit_rect(shot,Rect2i(740,524,440,556),Vector2i(i*440,0))
	check(sweep_sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/preview-sweep.png"))==OK,"Sweep")
	view.present(screen.field_cards[0].mesh,Rect2(700,300,520,364),true)
	var field_sheet := Image.create(1144,420,false,Image.FORMAT_RGB8)
	for i in 2:
		view.set_pointer(Vector2(2*i-1,0))
		for tick in 60: view._process(1./60.)
		for f in 6: await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		field_sheet.blit_rect(shot,Rect2i(674,272,572,420),Vector2i(i*572,0))
	check(field_sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/preview-field.png"))==OK,"Field sweep")
	paused = false
	app.queue_free()
	for frame in 5: await process_frame
	quit(failures)
