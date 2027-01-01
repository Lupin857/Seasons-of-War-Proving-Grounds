extends "res://tests/map_standards_test.gd"

func _check_stages() -> void:
	var bell = screen.table_bell
	var preview = screen.hover_preview.view._stage
	var lamp = screen.lighting
	if not check(is_instance_valid(bell.key_light),"Bell stage available"): return
	check(bell.button.stage.get_camera_3d().environment == screen.map_environment,"Bell shares map exposure")
	check(preview.camera.environment == screen.map_environment,"Mirage shares map exposure")
	for pair in [[bell.key_light,preview.key,screen.table.sun],[bell.fill_light,preview.fill,lamp.ceiling],[bell.bounce_light,preview.bounce,lamp.bounce]]:
		var source: DirectionalLight3D = pair[2]
		for target in [pair[0],pair[1]]:
			check(target.basis.is_equal_approx(source.global_basis),"Stage direction")
			check(target.light_color == source.light_color and target.light_energy == source.light_energy,"Stage color and energy")
			check(target.light_specular == source.light_specular and target.light_angular_distance == source.light_angular_distance,"Stage reflection settings")

func run() -> void:
	Motion.preview.animations = true
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var tuning = screen.hover_preview.tuning
	var defaults = preload("res://map/tabletop_defaults.gd").read("res://map/tabletop_defaults.json")
	for pair in [["Lighting", tuning.lighting], ["Materials", tuning.finishes], ["Camera", tuning.camera], ["Opening", tuning.opening]]:
		check(pair[1] == defaults[pair[0]], "Fresh F6 settings " + pair[0])
	for i in tuning.pages.get_tab_count():
		if tuning.pages.get_tab_title(i) == "Lighting": tuning.pages.current_tab = i
	check(tuning.current_settings()==tuning.lighting,"Lighting payload")
	await create_timer(1.25).timeout
	if screen.map_environment: _check_stages()
	await _check_wear_preview()
	# Every brass control is part of the saved Lighting tab, even folded.
	var saved_light: Dictionary = tuning.lighting.duplicate()
	for key in saved_light:
		if not str(key).begins_with("light_brass_"): continue
		var control: HSlider = tuning._sliders[key]
		check(is_equal_approx(control.value,saved_light[key]),"Brass default "+key)
		control.value = control.min_value if control.value != control.min_value else control.max_value
		check(is_equal_approx(tuning.current_settings()[key],control.value),"Brass Send payload "+key)
		control.value = saved_light[key]
	check(tuning.lighting == saved_light,"Restored all brass values")
	for wide in [false,true]:
		if wide:
			root.size = Vector2i(3440,1440)
			root.content_scale_size = root.size
			await process_frame
			screen.render()
			await create_timer(.3).timeout
		var suffix := "-wide" if wide else ""
		paused = true
		var sheet := Image.create(1280,540 if wide else 720,false,Image.FORMAT_RGB8)
		tuning._set_lighting({"light_card_gloss":.85})
		for i in range(tuning.DAYLIGHT.size()-1):
			var title: String = tuning.DAYLIGHT.keys()[i+1]
			tuning._daylight_selected(i+1)
			var settings: Dictionary = tuning.daylight_settings(title)
			for key in settings:
				check(is_equal_approx(tuning.lighting[key],settings[key]),title+" "+key)
			check(is_equal_approx(tuning.lighting.light_card_gloss,.85),"Preserves gloss")
			check(screen.table.sun.light_energy==screen.hover_preview.view._stage.key.light_energy,"Shared sun")
			if screen.map_environment: _check_stages()
			tuning._set_lighting({"light_card_gloss":1.})
			for frame in 5: await RenderingServer.frame_post_draw
			if "--capture" in OS.get_cmdline_user_args():
				var image := root.get_texture().get_image()
				var file := ProjectSettings.globalize_path("res://../.playtest/tent-%d%s.png" % [i,suffix])
				check(image.save_png(file)==OK,"Saved "+title)
				if i>0:
					image.convert(Image.FORMAT_RGB8)
					image.resize(640,sheet.get_height()/2,Image.INTERPOLATE_LANCZOS)
					sheet.blit_rect(image,Rect2i(Vector2i.ZERO,image.get_size()),Vector2i((i-1)%2*640,(i-1)/2*image.get_height()))
			tuning._set_lighting({"light_card_gloss":.85})
		if "--capture" in OS.get_cmdline_user_args():
			sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/tent-grid"+suffix+".png"))
		tuning._reset()
		paused = false
		tuning._sliders.light_enabled.value = 0
		check(is_equal_approx(screen.table.sun.light_energy,.76),"Original")
		await _capture("day"+suffix)
		tuning._light_preset(false)
		check(is_equal_approx(screen.table.sun.rotation_degrees.x,-float(tuning.lighting.light_angle)),"Tent angle")
		await _capture("tent"+suffix)
		if not wide:
			# Isolation needs a visible signal even when the saved tab mutes it.
			tuning._set_lighting({"light_contact":1., "light_cast":.95, "light_bow":1.})
			var sun: DirectionalLight3D = screen.table.sun
			var lamp = screen.lighting
			var stock = screen.hand_meshes[0][0].mesh
			var bowed = stock.mesh
			tuning._sliders.light_bow.value = 0
			check(stock.mesh != bowed,"Zero bow replaces exposed mesh")
			tuning._sliders.light_bow.value = 2
			check(stock.mesh != bowed,"Bow slider rebuilds exposed stock")
			for mode in range(1,7):
				tuning._diagnose(mode)
				check((sun.light_energy == 0.) == (mode == 2),"Key isolation")
				check(screen.hover_preview.view._stage.key.light_energy == sun.light_energy,"Mirage lighting follows board")
				if screen.map_environment: _check_stages()
				check((lamp.ceiling.light_energy == 0.) == (mode == 1),"Fill isolation")
				check((sun.shadow_opacity == 0.) == (mode in [2,3,5]),"Native cast isolation")
				check((lamp.contact_strength == 0.) == (mode in [4,5]),"Contact isolation")
				if mode == 6: await _capture("wear")
			tuning._reset()
			check(tuning.diagnostic == 0,"Diagnostics reset without saving")
		tuning._light_preset(true)
		tuning._set_lighting({"light_speed":1.})
		var start: float = screen.lighting.phase
		await process_frame
		await process_frame
		check(screen.lighting.phase>start,"Canopy drifts")
		tuning._reset()
		var saved = defaults.Lighting
		var expected_drift: float = saved.light_speed * .14 if saved.light_enabled and saved.light_motion else 0.
		check(is_equal_approx(screen.lighting.drift, expected_drift),"Reset canopy to saved motion")
	tuning._panel.show()
	tuning._clamp_panel()
	await _capture("lighting-panel")
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: lighting comparison, presets, F6 and canopy")
	quit(failures)

func _check_wear_preview() -> void:
	var view = screen.hover_preview.view
	var entries = screen.hand_meshes[0]
	var prints := {}
	var tested := false
	for entry in entries:
		if not prints.has(entry.action):
			prints[entry.action] = entry.mesh
			continue
		var first: MeshInstance3D = prints[entry.action]
		var second: MeshInstance3D = entry.mesh
		check(first.get_instance_shader_parameter("wear_seed") != second.get_instance_shader_parameter("wear_seed"),"Duplicate prints differ")
		var rect := Rect2(120,150,230,318)
		for card in [first,second]:
			view.present(card,rect,card == second)
			view._process(.6)
			check(view._stage.stock.get_instance_shader_parameter("wear_seed") == card.get_instance_shader_parameter("wear_seed"),"Preview follows copy")
		view._placement.side = 1
		view._placement.next_side = -1
		view.place(rect)
		check(view._stage.stock.get_instance_shader_parameter("wear_seed") == second.get_instance_shader_parameter("wear_seed"),"Side switch keeps wear")
		check(is_instance_valid(view._spare),"Crossfade swapped print stages")
		var back := preload("res://card_stock.gd").make("oasis-back")
		root.add_child(back)
		view.present(back,rect,true)
		back.queue_free()
		check(view._stage.stock.get_instance_shader_parameter("wear_seed") == -1.,"No stale marks")
		view.dismiss(true)
		tested = true
		break
	check(tested,"Fixture contains duplicate prints")

