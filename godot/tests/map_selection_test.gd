extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Feel = preload("res://map/feel.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", detail)

func _run() -> void:
	root.size = Vector2i(1440,810)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var screen = app.map_screen
	screen.pending_ai = true
	await create_timer(0.5).timeout
	var state = screen.rules.state
	for seat in 2:
		for entry in screen.hand_meshes[seat]:
			var available: bool = seat == 0 and screen.location_rects.keys().any(
				func(at): return screen.rules.can_place_order(0,entry.action,at))
			check(entry.mesh.has_node("SelectionFX") == available, "Only legal local hand actions glow")
	state.phase = "resolve"
	state.active = 0
	for stack in state.board.stacks: stack.clear()
	for site in 2:
		for seat in [1-site, site]:
			state.board.stacks[site].append({"action":"Produce","seat":seat,"at":site})
	screen.render()
	await process_frame
	for site in 2:
		check(not screen.order_meshes[site][0].has_node("SelectionFX"), "Covered orders are never actionable")
		check(screen.order_tops[site].mesh.has_node("SelectionFX") == (site == 0), "Only exposed local orders glow")
	var fx = screen.order_tops[0].mesh.get_node_or_null("SelectionFX")
	if fx:
		var original: float = Feel.values.rim_px
		Feel.values.rim_px = 2.0
		await process_frame
		check(is_equal_approx(fx.mesh.material.get_shader_parameter("rim_px"),2.0), "F6 updates live cards")
		Feel.values.rim_px = original
	state.active = 1
	screen.render()
	for site in 2:
		check(not screen.order_tops[site].mesh.has_node("SelectionFX"), "No actionable orders on the rival turn")
	if failures == 0: print("PASS: selection eligibility, hidden orders and live shader controls")
	quit(1 if failures else 0)
