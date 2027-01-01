extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Prints = preload("res://map/order_prints.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, detail: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL: ", detail)

func _check_print(card: MeshInstance3D, seat: int, action := "") -> void:
	var back := Prints.back(seat)
	var face := Prints.face(seat, action) if action else back
	for side in 2:
		var path := face if side == 0 else back
		var material: ShaderMaterial = card.get_surface_override_material(side)
		var texture: Texture2D = material.get_shader_parameter("print_art")
		_check(texture.resource_path == path, "Expected %s on surface %d, got %s" % [path, side, texture.resource_path])

func _run() -> void:
	root.size = Vector2i(1600, 900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var screen = app.map_screen
	screen.pending_ai = true
	_check(Prints.back(0) != Prints.back(1), "Orders identify the owner")
	for seat in 2:
		_check(not screen.hand_meshes[seat].is_empty(), "Planning hand exists")
		for entry in screen.hand_meshes[seat]:
			if seat == 1: _check(entry.action == "", "Rival orders remain anonymous")
			_check_print(entry.mesh, seat, entry.action)
		for action in screen.Rules.ACTIONS:
			# A revealed card starts facing away from us. The reverse must
			# match the visible stack throughout the approach and turn.
			var card: MeshInstance3D = screen.board.place_card(Rect2(50, 50, 100, 140), Prints.face(seat, action))
			_check_print(card, seat, action)
			card.queue_free()
	var stack: Array = screen.rules.state.board.stacks[1]
	stack.clear()
	for seat in [0, 1]:
		stack.append({"action":"Mobilize", "seat":seat, "at":1})
	screen.render(true)
	for seat in 2:
		_check_print(screen.order_meshes[1][seat], seat)
	if not failures: print("PASS: Map order hands, hidden stacks and both sides of each revealed order")
	quit(1 if failures else 0)
