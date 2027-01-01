extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Feel = preload("res://map/feel.gd")
var failures := 0

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", detail)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1440, 810)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var screen = app.map_screen
	screen.pending_ai = true
	await create_timer(0.5).timeout
	var table = screen.table
	var card: MeshInstance3D = screen.hand_meshes[0][0].mesh
	var rest: Transform3D = card.global_transform
	var start: Vector2 = table.cam.unproject_position(rest.origin)
	# The hand now sits close to the lens. Obstacles remain on the board.
	var floor_y: float = maxf(1.65,screen.board.standard_clearance())
	var hand_height: float = screen.card_height * screen.Tabletop.L.HAND_SCALE
	table.begin_map_drag(card, start, floor_y, hand_height)
	var pointer := start + Vector2(260, -200)
	table._track_drag(pointer)
	table._follow_held(1.0 / 60.0)
	var grip: Vector2 = table.cam.unproject_position(card.to_global(table.anchor))
	check(grip.distance_to(pointer) < 10.0, "Fast drag remains near cursor")
	if Feel.values.grip_trail == 0.:
		check(grip.distance_to(pointer)<.1,"Zero trail locks grip without disabling tilt")
	check(card.global_position.y - table._low_edge_depth(card.global_basis) >= floor_y, "Tilt clears stack")
	table.map_drag_target = pointer + Vector2(60, 0)
	for i in 60: table._follow_held(1.0 / 60.0)
	grip = table.cam.unproject_position(card.to_global(table.anchor))
	check(table.mouse == pointer, "Magnet preserves hit point")
	check(grip.distance_to(pointer + Vector2(60, 0) * float(Feel.values.magnet)) < 0.1, "Magnet pulls the card only")
	check(table.lean.length() < 0.001, "Card settles at rest")
	var hand_quad: PackedVector2Array = table._face_quad(card.global_transform)
	check(absf(hand_quad[0].distance_to(hand_quad[3]) - hand_height) < 2.0, "Hand pickup keeps its displayed height (%f vs %f)" % [hand_quad[0].distance_to(hand_quad[3]),hand_height])
	check(card.global_basis.get_scale().is_equal_approx(screen.board.stock_scale()),"Picked hand retains world dimensions")
	var motion: Tween = table.end_map_drag()
	check(table.map_drag_target == Vector2.INF, "Cancel clears magnet")
	await motion.finished
	check(card.global_transform.is_equal_approx(rest), "Arc lands at original pose")
	# A tray offer has no fan slot or resting pose metadata. Its initial world
	# proportions include the projection correction from the far end of the table.
	var tray := Node3D.new()
	screen.board.root.add_child(tray)
	var offer: MeshInstance3D = screen.board.place_card(Rect2(448, 45, 108, 151), "oasis-back", 0.41, Color.WHITE, Vector2.ZERO, tray)
	var original := offer.global_transform
	var corner: Vector2 = table.cam.unproject_position(offer.to_global(Vector3(0.48, 0.013, -0.55)))
	table.begin_map_drag(offer, corner, floor_y, hand_height)
	offer.reparent(screen.board.root)
	check(offer.scale.is_equal_approx(original.basis.get_scale()), "No pickup size jump")
	var max_tilt: float = Feel.values.drag_tilt
	Feel.values.drag_tilt = 24.0
	for i in 16:
		table._track_drag(corner + Vector2(24, 18) * i)
		table._follow_held(1.0 / 60.0)
		check(offer.global_position.y - table._low_edge_depth(offer.global_basis) >= floor_y, "Fast corner drag stays above stack")
	Feel.values.drag_tilt = max_tilt
	for i in 60: table._follow_held(1.0 / 60.0)
	var quad: PackedVector2Array = table._face_quad(offer.global_transform)
	var height := quad[0].distance_to(quad[3])
	check(absf(height - hand_height) < 4.0, "Tray offer rises to hand size (%f vs %f)" % [height,hand_height])
	check(offer.global_basis.get_scale().is_equal_approx(original.basis.get_scale()),"Tray stock never expands")
	var size: Vector2 = table.FACE_SIZE * Vector2(offer.scale.x, offer.scale.z)
	check(absf(size.x / size.y - 5.0/7.0) < 0.001, "Held stock is rigid 5:7")
	var angle := rad_to_deg(offer.global_basis.y.normalized().angle_to(table.cam.global_basis.z))
	check(angle > 0.5 and angle < 4.0, "A stationary corner grip retains subtle tilt")
	check(table.cam.unproject_position(offer.to_global(table.anchor)).distance_to(table.mouse) < 0.1, "Resized card preserves the grip")
	await table.end_map_drag().finished
	check(offer.global_transform.is_equal_approx(original), "Cancelled tray offer restores position, rotation and scale")
	if failures == 0: print("PASS: Map drag tracking, clearance, magnet and return")
	quit(1 if failures else 0)
