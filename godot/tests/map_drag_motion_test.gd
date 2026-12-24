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
	var floor_y: float = rest.origin.y + 0.25
	table.begin_map_drag(card, start, floor_y)
	var pointer := start + Vector2(260, -200)
	table._track_drag(pointer)
	table._follow_held(1.0 / 60.0)
	var grip: Vector2 = table.cam.unproject_position(card.to_global(table.anchor))
	check(grip.distance_to(pointer) < 10.0, "Fast drag remains near cursor")
	check(card.global_position.y - table._low_edge_depth(card.global_basis) >= floor_y, "Tilt clears stack")
	table.map_drag_target = pointer + Vector2(60, 0)
	for i in 60: table._follow_held(1.0 / 60.0)
	grip = table.cam.unproject_position(card.to_global(table.anchor))
	check(table.mouse == pointer, "Magnet preserves hit point")
	check(grip.distance_to(pointer + Vector2(60, 0) * float(Feel.values.magnet)) < 0.1, "Magnet pulls the card only")
	check(table.lean.length() < 0.001, "Card settles at rest")
	var motion: Tween = table.end_map_drag()
	check(table.map_drag_target == Vector2.INF, "Cancel clears magnet")
	await motion.finished
	check(card.global_transform.is_equal_approx(rest), "Arc lands at original pose")
	if failures == 0: print("PASS: Map drag tracking, clearance, magnet and return")
	quit(1 if failures else 0)
