extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Stock = preload("res://map/tile_stock.gd")
const Layout = preload("res://map_lab/layout.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var s = app.map_screen
	s.pending_ai = true
	await create_timer(0.65).timeout
	s._unit_click(s.rules.state.players[0].units[0],3)
	await create_timer(0.85).timeout
	var fan = s.board_fan
	var receiver: MeshInstance3D = fan.cards[0].node
	var caster: MeshInstance3D = fan.cards[1].node
	for card in [receiver,caster]:
		var measured := Vector2(card.global_basis.x.length(),card.global_basis.z.length()) * Layout.Stock.FACE_SIZE
		if not measured.is_equal_approx(Layout.WORLD_CARD):
			printerr("FAIL: Inspector must enlarge by moving physical cards closer to the camera")
			quit(1)
			return
	var strength: Vector3 = receiver.get_instance_shader_parameter("fan_shadow_strength")
	if caster.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED or receiver.mesh != Stock.meshes[false] or strength.x <= 0.0 or caster.get_instance_shader_parameter("fan_shadow_strength") != Vector3.ZERO:
		printerr("FAIL: Stock or overlap order differs from the physical stack")
		quit(1)
		return
	if DisplayServer.get_name() != "headless":
		# Keep both cards in place. Compare the same print with only its
		# receiving shader disabled, so even a hidden shadow fails this test.
		await RenderingServer.frame_post_draw
		var shaded := root.get_texture().get_image()
		receiver.set_instance_shader_parameter("fan_shadow_strength",Vector3.ZERO)
		await RenderingServer.frame_post_draw
		var unshaded := root.get_texture().get_image()
		var edge: PackedVector2Array = s.table._face_quad(caster.global_transform)
		var hits := 0
		for i in range(10,90):
			var point := edge[0].lerp(edge[3],i / 100.0)
			for d in range(2,9):
				var pixel := Vector2i(point - Vector2.RIGHT * d)
				if unshaded.get_pixelv(pixel).get_luminance() - shaded.get_pixelv(pixel).get_luminance() > 0.025:
					hits += 1
		print("Inspector contact samples ",hits)
		if hits < 100:
			printerr("FAIL: The shadow is hidden under the top sheet")
			quit(1)
			return
	caster.global_position += fan.cam.global_basis.z * 0.28
	await process_frame
	await process_frame
	if receiver.get_instance_shader_parameter("fan_shadow_strength") != Vector3.ZERO:
		printerr("FAIL: Detached sheet left a false contact shadow")
		quit(1)
		return
	print("PASS: Inspector cardstock, shadow direction and separation")
	quit()
