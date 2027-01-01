extends "res://tests/map_formation_battle_test.gd"

# --oiled exercises the live Materials toggle using only exported resources.
const Walnut = preload("res://map/walnut_planks.gd")

func run() -> void:
	seed(540314)
	var oiled := "--oiled" in OS.get_cmdline_user_args()
	var textured := oiled or "--textured" in OS.get_cmdline_user_args()
	var opening := "--opening" in OS.get_cmdline_user_args()
	var narrow := "--standard" in OS.get_cmdline_user_args()
	root.size = Vector2i(1920,1080) if narrow else Vector2i(3440,1440)
	if "--report" in OS.get_cmdline_user_args():
		root.size = Vector2i(3440,1377)
	root.content_scale_size = root.size
	var dir := ProjectSettings.globalize_path("res://../.playtest/")
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	if opening:
		Motion.preview.animations = true
		screen._new_map()
		screen.opening.playing = false
		screen.opening.seek(screen,1.0198)
		for i in 12: await RenderingServer.frame_post_draw
		check(preload("res://tests/lab_rig.gd").apply_mode(screen,2),"Opening C")
	else:
		screen._reset_fixture(true)
		screen.pending_ai = true
		await create_timer(1.5).timeout
	paused = true
	var tuning = screen.hover_preview.tuning
	tuning.finishes.wood_planks = 0.
	tuning.materials_changed.emit()
	var board: Node3D = screen.board.root
	var plane: MeshInstance3D = screen.tabletop.walnut.plane
	if not check(plane != null,"Found original walnut"):
		quit(1)
		return
	if textured:
		var wood := plane.material_override as ShaderMaterial
		check(wood.get_shader_parameter("surface_art") == screen.tabletop.materials.wood,"Live walnut color")
		check(wood.get_shader_parameter("relief_map") == screen.tabletop.RELIEF[0],"Live walnut relief")
		check(wood.get_shader_parameter("span") == Vector2(56,34),"Walnut texel scale")
	else:
		var clay := StandardMaterial3D.new()
		clay.albedo_color = Color("#878582")
		clay.roughness = .54
		plane.material_override = clay
	var model: Node3D
	if oiled:
		tuning.finishes.wood_planks = 1.
		tuning.materials_changed.emit()
		model = screen.tabletop.walnut.model
		if not check(is_instance_valid(model) and model.visible and not plane.visible, "Live planks enabled"):
			quit(1)
			return
	else:
		model = (load(Walnut.MODEL_PATH) as PackedScene).instantiate()
		board.add_child(model)
	var bounds := AABB()
	var pieces := model.find_children("*","MeshInstance3D",true,false)
	check(pieces.size() == 13,"Twelve planks and backing")
	for piece in pieces:
		if not oiled: piece.material_override = plane.material_override
		var local: Transform3D = board.global_transform.affine_inverse()*piece.global_transform
		var piece_bounds: AABB = local * piece.get_aabb()
		bounds = bounds.merge(piece_bounds)
		if textured:
			piece.cast_shadow = plane.cast_shadow
			check(_top_uvs_match(piece,local),"Walnut grain orientation and scale on "+str(piece.name))
		if oiled:
			if piece.name == &"Backing":
				check(absf(piece_bounds.end.y+.01)<.0001,"Backing just under bevel")
			else:
				var plank := piece.material_override as ShaderMaterial
				check(plank.get_shader_parameter("surface_art").resource_path == Walnut.COLOR_PATH,"Imported walnut artwork")
				check(plank.get_shader_parameter("relief_map").resource_path == Walnut.RELIEF_PATH,"Packed walnut relief")
				check(plank.get_shader_parameter("span") == Vector2(56,34),"Plank surface scale")
	var depth := .36 if oiled else .39
	check(bounds.size.is_equal_approx(Vector3(56,depth,34)) and absf(bounds.end.y)<.0001,"Godot footprint and level")
	print("TABLE FIT ",pieces.size()," meshes ",bounds)
	var cam: Camera3D = screen.table.cam
	var views := ["opening"] if opening else ["game","joint"]
	for view in views:
		if view == "joint":
			# Inspect a bare section outside the occupied map.
			cam.position = Vector3(18,2.2,4.6)
			cam.look_at(Vector3(16,0,0))
		var pose := cam.global_transform
		for variant in ["plane","boards"]:
			if oiled:
				tuning.finishes.wood_planks = float(variant == "boards")
				tuning.materials_changed.emit()
				check(plane.visible == (variant == "plane") and model.visible != plane.visible,"Exclusive wood toggle")
				check(screen.tabletop.walnut.model == model,"Reuse model on repeated switches")
			else:
				plane.visible = variant == "plane"
				model.visible = not plane.visible
			for i in 10: await RenderingServer.frame_post_draw
			check(cam.global_transform == pose,"Locked camera")
			var frame := root.get_texture().get_image()
			var prefix := "standard-" if narrow else "table-"
			if oiled: prefix = "oil-"+prefix
			elif textured: prefix = "walnut-"+prefix
			check(frame.save_png(dir+prefix+view+"-"+variant+".png")==OK,"Capture "+variant)
	paused = false
	app.queue_free()
	for i in 5: await process_frame
	if not failures:
		if oiled: print("PASS: tabletop oil")
		else: print("PASS: tabletop walnut" if textured else "PASS: tabletop graybox")
	quit(failures)

# The broad top faces use the live plane's UVs. Bevels and sides wrap separately.
func _top_uvs_match(piece: MeshInstance3D, local: Transform3D) -> bool:
	var arrays := piece.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_TEX_UV] == null: return false
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var top := piece.get_aabb().end.y
	var count := 0
	for i in vertices.size():
		if absf(vertices[i].y-top) > .0001: continue
		var p := local * vertices[i]
		var expected := Vector2(.5+p.x/56.,.5+p.z/34.)
		if uvs[i].distance_to(expected) > .0001: return false
		count += 1
	return count >= 4
