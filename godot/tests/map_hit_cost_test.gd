extends "res://tests/map_formation_battle_test.gd"

# Reference the old exhaustive selection at exactly the same visible poses.
func original(point: Vector2) -> Button:
	var winner: Button
	var best := INF
	for hit in screen.card_hits:
		if not is_instance_valid(hit) or not hit.is_visible_in_tree() or not is_instance_valid(hit.card) or not hit.card.is_visible_in_tree(): continue
		if hit.card == screen.drag_mesh: continue
		var pose: Transform3D = screen.hover_preview.visible_pose(hit.card) if hit.has_meta("fan_card") else hit.card.global_transform
		var depth: float = screen.table._pose_hit_depth(pose, point)
		if hit.card == screen.table.hovered_card:
			depth = minf(depth,screen.table._card_hit_depth(hit.card,point,true))
		if depth < best:
			best = depth
			winner = hit
	return winner

func compare_at(point: Vector2) -> void:
	var expected := original(point)
	check(screen._front_card(point) == expected,"Direct pick at %s" % point)
	for hit in screen.card_hits:
		var accepted: bool = hit.front_card.call(point) == hit
		check(accepted == (hit == expected),"Projected control match at %s" % point)

func compare_quad(card: MeshInstance3D) -> void:
	var table = screen.table
	var pose := card.global_transform
	check(table._cached_face_quad(card,pose)==table._face_quad(pose),"Projection follows card and camera")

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
	await create_timer(1.).timeout
	for y in 10:
		for x in 24: compare_at(Vector2(55+140*x,62+144*y))
	var camera: Camera3D = screen.table.cam
	var card: MeshInstance3D = screen.hand_meshes[0][0].mesh
	var start := card.global_transform
	var point := camera.unproject_position(start.origin)
	compare_at(point)
	compare_quad(card)
	card.hide()
	compare_at(point)
	card.show()
	screen.drag_mesh = card
	compare_at(point)
	screen.drag_mesh = null
	# No frame boundary between mutations. A frame-number-only cache fails.
	card.global_position.x += 1.3
	compare_at(point)
	compare_quad(card)
	var view := camera.transform
	var fov := camera.fov
	camera.position.z += .4
	compare_quad(card)
	camera.fov += 3.
	compare_quad(card)
	compare_at(point)
	camera.fov = fov
	camera.transform = view
	card.global_transform = start
	compare_quad(card)
	compare_at(point)
	# Report costs rather than testing a machine-specific timing threshold.
	var bindings := {}
	for hit in screen.card_hits: bindings[hit] = hit.front_card
	for reference in [true,false]:
		for hit in bindings:
			hit.front_card = original if reference else bindings[hit]
		for pos in [Vector2(40,45),Vector2(1720,1250),Vector2(1720,680)]:
			var begin := Time.get_ticks_usec()
			for i in 40: mouse(pos+Vector2(i%2,0),false)
			print("Pointer ", "reference" if reference else "live", " ",pos," ms/event ",(Time.get_ticks_usec()-begin)/40000.)
	app.queue_free()
	for i in 5: await process_frame
	if not failures: print("PASS: Card picking, overlap, same-frame pose and lens changes")
	quit(failures)
