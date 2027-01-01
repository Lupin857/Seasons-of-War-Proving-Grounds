extends "res://tests/map_formation_battle_test.gd"

# Exercise the real F6 controls and the normal bell stage. Keep the screen
# crop fixed on the default position so resizing never moves the backdrop.
var out_dir := ProjectSettings.globalize_path("res://../.playtest/bellsize/")
var lane := Rect2i()

func _save(image: Image, label: String) -> void:
	check(image.save_png(out_dir + label + ".png") == OK, "Save " + label)

func _refresh(button) -> void:
	button.stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	button.queue_redraw()
	for i in 4: await RenderingServer.frame_post_draw

func _capture(button, label: String) -> void:
	await _refresh(button)
	var image := root.get_texture().get_image()
	var stage: Image = button.stage.get_texture().get_image()
	var bounds := stage.get_used_rect()
	var rect: Rect2 = button._stage_rect()
	rect.position += button.global_position
	var scale := rect.size / Vector2(stage.get_size())
	var foot := Rect2(rect.position + Vector2(bounds.position) * scale, Vector2(bounds.size) * scale)
	var plate: Rect2 = button.ground * button.plate
	plate.position += button.global_position
	print(label, " center ", rect.get_center(), " rendered extent ", foot)
	check(Rect2(lane).encloses(foot), "Whole bell in crop " + label)
	check(Rect2(lane).encloses(plate) and not foot.intersects(plate), "Plate clear of bell " + label)
	check(Rect2i(Vector2i.ZERO, stage.get_size()).grow(-2).encloses(bounds) and bounds.size.x > stage.get_width() * .6, "Stage fit " + label)
	check(image.get_size() == root.size, "Full capture resolution")
	_save(image, "board-" + label)
	_save(image.get_region(lane), "lane-" + label)

func _check_model(button) -> void:
	check(button.model.is_visible_in_tree() and button.striker.is_visible_in_tree(), "Visible active bell")
	check(button.model.is_ancestor_of(button.striker), "Plunger belongs to active bell")
	var parts := ["BellShell", "BellPlate", "Striker"]
	for name in parts:
		var nodes: Array[Node] = button.projection.find_children(name, "MeshInstance3D", true, false)
		if not check(nodes.size() == 1, "Unique " + name): continue
		var part := nodes[0] as MeshInstance3D
		check(part.is_visible_in_tree() and part.mesh != null and part.get_active_material(0) is ShaderMaterial, "Finished mesh " + name)
		var format: int = part.mesh.surface_get_format(0)
		check((format & Mesh.ARRAY_FORMAT_TEX_UV) != 0, "Texture coordinates " + name)
		check((format & Mesh.ARRAY_FORMAT_TEX_UV2) != 0, "Turned UVs " + name)
		check(part.get_instance_shader_parameter("bell_part") == parts.find(name), "Material region " + name)
		if name == "Striker": check(part == button.striker, "Press drives actual striker mesh")

func _detail(button, label: String) -> void:
	var saved: Transform3D = button.projection.transform
	var size: Vector2i = button.stage.size
	button.stage.size = Vector2i(768, 768)
	button.projection.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(16.)), Vector3.DOWN * .77)
	var sheet: Image
	var samples := [0, 38, 75, 110, 150, 190, 235, 285, 330, 390, 420, 460]
	button.age = 0.
	for index in samples.size()+1:
		if index < samples.size():
			button._process(samples[index] * .001 - button.age)
		if index == 2:
			check(is_equal_approx(button.striker.position.y, -.18), "Full striker travel")
		elif index == samples.size():
			check(is_zero_approx(button.striker.position.y), "Striker returns to rest")
			check(is_zero_approx(button.model.rotation.z), "Bell settles")
			button.projection.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(7.)), Vector3.DOWN * .82)
		await _refresh(button)
		var image: Image = button.stage.get_texture().get_image()
		var background := Image.create(768, 640, false, image.get_format())
		background.fill(Color("#363939"))
		background.blend_rect(image, Rect2i(0, 64, 768, 640), Vector2i.ZERO)
		if index == 0:
			sheet = Image.create(768*4,640*3,false,image.get_format())
			_save(background,"rest-" + label)
		if index == 2: _save(background,"press-" + label)
		if index == samples.size():
			_save(background,"profile-" + label)
		else:
			sheet.blit_rect(background,Rect2i(0,0,768,640),Vector2i(index%4*768,floori(index/4.)*640))
	_save(sheet,"stroke-" + label)
	button.stage.size = size
	button.projection.transform = saved

func _measure_press(button, percent: int) -> void:
	# Repeat the same moving frames. Measure the bell viewport separately.
	var vp: RID = button.stage.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var frames: Array[float] = []
	var gpu: Array[float] = []
	for i in 112:
		if i % 28 == 0: button.age = 0.
		button._process(1./60.)
		var start := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if i >= 28:
			frames.append((Time.get_ticks_usec()-start)/1000.)
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	frames.sort()
	gpu.sort()
	print("Bell ",percent," ",root.size," frame median/p95 ",frames[41]," ",frames[79],
		" stage GPU median/p95 ",gpu[41]," ",gpu[79]," draws ",
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," MiB ",
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.)
	RenderingServer.viewport_set_measure_render_time(vp,false)

func _compare(wide: bool) -> void:
	var button = screen.table_bell.button
	var tuning = screen.hover_preview.tuning
	var slider: HSlider = tuning._sliders.bell_size
	var tag := "wide" if wide else "standard"
	check(button.is_visible_in_tree(), "Bell visible")
	var saved := slider.value
	check(saved == tuning.opening.bell_size, "Saved bell size")
	slider.value = 96.
	var center := Vector2i(button.global_position + button._stage_rect().get_center())
	var size := Vector2i(560, 416)
	lane = Rect2i((center - Vector2i(320, 178)).clamp(Vector2i.ZERO, root.size - size), size)
	var initial: Rect2 = button._stage_rect()
	var initial_pos: Vector2 = button.global_position
	var light: Basis = screen.table.sun.basis
	for percent in [96, 45, 155]:
		slider.value = percent
		check(tuning.opening.bell_size == percent, "F6 bell size " + str(percent))
		_check_model(button)
		var extent: float = button._stage_rect().size.x
		if percent == 45: check(extent < initial.size.x, "Smaller bell at 45%")
		if percent == 155: check(extent > initial.size.x, "Larger bell at 155%")
		var label := str(percent)
		await _capture(button, tag + "-" + label)
		if not wide:
			if percent == 96: await _detail(button, label)
			screen.table.sun.basis = Basis(Vector3.UP, PI) * light
			screen.table_bell.sync_lighting(screen)
			await _capture(button, "reverse-" + label)
			screen.table.sun.basis = light
			screen.table_bell.sync_lighting(screen)
		elif percent != 96:
			await _measure_press(button, percent)
	slider.value = 96.
	check(button._stage_rect().is_equal_approx(initial) and button.global_position.is_equal_approx(initial_pos), "Restore baseline bell placement")
	slider.value = saved

func run() -> void:
	seed(472391)
	DirAccess.make_dir_recursive_absolute(out_dir)
	for wide in [false, true]:
		root.size = Vector2i(3440, 1440) if wide else Vector2i(1920, 1080)
		root.content_scale_size = root.size
		var app = Lab.instantiate()
		root.add_child(app)
		await process_frame
		await process_frame
		screen = app.map_screen
		screen._reset_fixture(true)
		screen.pending_ai = true
		screen.hover_preview.tuning._set_lighting({"light_motion": 0., "light_dust_amount": 0.})
		await create_timer(2.).timeout
		paused = true
		screen.lighting.reflect_cursor(Vector2(-1., -1.), Vector2(root.size))
		screen.table_bell.button.sync_cursor()
		await _compare(wide)
		paused = false
		app.queue_free()
		for i in 6: await process_frame
		if failures: break
	if not failures: print("PASS: Bell size review")
	quit(failures)
