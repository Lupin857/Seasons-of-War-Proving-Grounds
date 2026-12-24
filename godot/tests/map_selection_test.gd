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
	var action: String = screen.hand_meshes[0][0].action
	var held = screen.hand_meshes[0][0].mesh
	var held_fx = held.get_node("SelectionFX")
	screen.drag_mesh = held
	await create_timer(0.2).timeout
	check(held_fx.visible and held_fx._strength > 1.0, "A held card stays lit and sheds sand")
	var trail = held_fx._wake
	check(is_instance_valid(trail) and trail.emitting, "Held card has a continuous trail")
	await process_frame
	var rest: Vector3 = held.global_position
	held.global_position += Vector3.RIGHT * 0.5
	await process_frame
	check(trail.process_material.get_shader_parameter("emission") > 0.0, "Movement releases grains")
	held.global_position = rest
	screen.drag_mesh = null
	await create_timer(0.2).timeout
	check(is_instance_valid(trail) and not trail.emitting, "Released grains linger without emitting")
	screen._choose_order(action, 0)
	await create_timer(0.04).timeout
	var fading = screen.hand_meshes[0][1].mesh.get_node_or_null("SelectionFX")
	if fading:
		check(fading._fade > 0.0 and fading._fade < 1.0, "Non-selected cards fade out gradually")
	await create_timer(0.34).timeout
	for i in screen.hand_meshes[0].size():
		var rim = screen.hand_meshes[0][i].mesh.get_node_or_null("SelectionFX")
		check((rim != null and rim.visible) == (i == 0), "Selection dims other orders")
	var legal := 0
	for at in screen.location_rects:
		var quad = screen._order_target_quad(at)
		var shown: bool = screen.choice_guides.any(func(guide): return guide.visible and guide.polygon == quad)
		check(shown == screen.rules.can_place_order(0,action,at), "Only legal destinations glow")
		if shown: legal += 1
	check(legal > 0, "Selection illuminates a destination")
	var destination = screen.choice_guides.front()
	screen._cancel_order_choice()
	await process_frame
	await process_frame
	check(screen.choice_guides.is_empty(), "Cancel clears destinations")
	check(is_instance_valid(destination) and destination._fade < 1.0, "Cancelled guides fade after input is removed")
	for entry in screen.hand_meshes[0]:
		var rim = entry.mesh.get_node_or_null("SelectionFX")
		if rim: check(rim.visible, "Cancel relights the hand")
	await create_timer(0.2).timeout
	check(not is_instance_valid(destination), "Guide is freed after fading")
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
	state.active = 0
	state.board.stacks[1].append({"action":"Mobilize","seat":0,"at":1})
	check(screen.rules.reveal(1), "Open Mobilize")
	screen.render()
	await process_frame
	var origins: Array = screen.rules.origins(0,1).map(func(unit): return unit.id)
	check(not origins.is_empty(), "Fixture has eligible units")
	for id in screen.unit_visuals:
		check(screen.unit_visuals[id].mesh.has_node("SelectionFX") == (id in origins), "Only movable units glow")
	state.phase = "resolve"
	state.board.stacks[3].append({"action":"Shop","seat":0,"at":3})
	check(screen.rules.reveal(3), "Open Shop")
	state.market.unit_decks[2].clear()
	screen.render()
	await process_frame
	var lit := 0
	for child in screen.merchant.group.get_children():
		if child.has_meta("deck_height") and child.has_node("SelectionFX"): lit += 1
	check(lit == 2, "Two available decks glow")
	for source in screen.shop_sources.values():
		check(not source.mesh.has_node("SelectionFX"), "No purchase glow before drawing")
	for draw in 2: check(screen.rules.draw_units(0,1), "Draw to unlock purchases")
	state.players[0].water = 1
	screen.render()
	await process_frame
	for index in screen.shop_sources:
		var source = screen.shop_sources[index]
		check(source.mesh.has_node("SelectionFX") == screen.rules.can_start_purchase(0,index), "Only legal purchases glow")
	await create_timer(2.1).timeout
	check(not is_instance_valid(trail), "Spent trail is freed")
	if failures == 0: print("PASS: selection eligibility, hidden orders and live shader controls")
	quit(1 if failures else 0)
