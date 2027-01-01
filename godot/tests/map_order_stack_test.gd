extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Motion = preload("res://game_motion.gd")
var screen
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL: ", label)

func poses() -> Array:
	return screen.order_meshes[0].map(func(mesh): return mesh.global_transform)

func check_rest(before: Array, label: String) -> void:
	for index in before.size():
		var mesh: MeshInstance3D = screen.order_meshes[0][index]
		check(mesh.global_transform.is_equal_approx(before[index]), "%s moved card %d" % [label, index])

func wait_motion(before: Array, label: String) -> void:
	for frame in 480:
		check_rest(before, label)
		if failures > 0 or not (screen.placing_order or screen.resolving_motion): return
		await process_frame
	check(false, label + " did not complete")

func _run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	Motion.preview["animations"] = true
	var state = screen.rules.state
	for stack in state.board.stacks: stack.clear()
	var pile: Array = state.board.stacks[0]
	for i in 6:
		pile.append({"seat": i % 2, "at": 0, "action": "Produce"})
	state.active = 0
	state.first = 1
	screen.render()
	for seat in 2:
		var before := poses()
		screen._submit_order("Mobilize", 0, seat)
		await wait_motion(before, "Placement")
		check(pile.size() == 7 + seat and pile.back().seat == seat, "Both players add to one stack")
		if failures: break
	if not failures:
		var remaining := poses()
		remaining.pop_back()
		screen._reveal_order(0)
		await wait_motion(remaining, "Reveal")
		check(pile.size() == 7 and pile.back().seat == 0, "Only rival top removed")
		# A change of control on this field or its neighbor cannot redirect
		# the existing fan, including after the next map redraw.
		for unit in screen.rules.at(0, 0): unit.at = 3
		for unit in screen.rules.at(1, 1): unit.at = 0
		screen.render()
		check_rest(remaining, "Changed control")
		screen.rules.finish_order()
		screen.render()
		var top: MeshInstance3D = screen.order_tops[0].mesh
		var hit = screen._front_card(screen.table.cam.unproject_position(top.global_position))
		check(hit != null and hit.card == top and hit.has_meta("mirage"), "Exposed owner's card remains pickable")
	if not failures: print("PASS: Stationary shared order stack during placement, resolution and control changes")
	quit(1 if failures else 0)
