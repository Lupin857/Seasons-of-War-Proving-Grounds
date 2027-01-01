extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Feel = preload("res://map/feel.gd")
const Stock = preload("res://card_stock.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", detail)

func check_print_edge(mesh: MeshInstance3D, ink: ShaderMaterial) -> void:
	var face: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cut := Vector2.ZERO
	for point in face:
		cut = cut.max(Vector2(absf(point.x), absf(point.z)))
	var half_size: Vector2 = ink.get_shader_parameter("half_size")
	var inset: float = ink.get_shader_parameter("print_inset")
	var edge := Stock.FACE_SIZE * 0.5 * (half_size - Vector2.ONE * inset) / half_size
	check(edge.distance_to(cut) < 0.0001, "Stroke ends at the printed cut on both axes")

func check_guide(screen, location: int) -> void:
	var guide = screen._make_guide(screen, location, true)
	check(guide.polygon == screen._order_target_quad(location), "Rim never changes the drop area")
	var data: Array = guide.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var half_size: Vector2 = guide.mesh.surface_get_material(0).get_shader_parameter("half_size")
	var ink: ShaderMaterial = guide.mesh.surface_get_material(0)
	check(ink.get_shader_parameter("cloth") == (location >= 3), "Wide glints apply to rugs only")
	if location < 3: check_print_edge(screen.field_cards[location].mesh, ink)
	# Sample the physical outline used for picking, excluding halo padding.
	for i in 4:
		var t := (Vector2.ONE + half_size / uv[i]) * 0.5
		var p := vertices[0].lerp(vertices[1], t.x).lerp(vertices[3].lerp(vertices[2], t.x), t.y)
		if location >= 3:
			var corner: Vector3 = screen.tabletop.rug_corners[location - 3][i]
			check(Vector2(p.x, p.z).distance_to(Vector2(corner.x, corner.z)) < 0.01,
				"Base %d highlight meets cloth corner %d" % [location, i])
		else:
			var pixel: Vector2 = screen.table.cam.unproject_position(p)
			check(pixel.distance_to(guide.polygon[i]) < 0.5, "Printed battlefield and rim agree within half a pixel")
	guide.queue_free()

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
	var tuning = screen.hover_preview.tuning
	var camera: Camera3D = screen.table.cam
	var original_pose := camera.transform
	tuning.pages.current_tab = 5
	for setting in [Vector2(0, 1.6), Vector2(35, 0.7)]:
		tuning._sliders.angle.value = setting.x
		tuning._sliders.height.value = setting.y
		await process_frame
		await process_frame
		check(is_equal_approx(camera.rotation_degrees.x, setting.x - 90.0), "F6 changes camera angle")
		check(is_equal_approx(camera.position.y - screen.table.REST, (original_pose.origin.y - screen.table.REST)*setting.y), "F6 changes camera height")
		for at in 5: check_guide(screen, at)
		var middle = screen.field_cards[1]
		check(screen._front_card(middle.rect.get_center()).card == middle.mesh, "Picking follows camera")
	tuning._reset()
	await create_timer(0.3).timeout
	check(camera.transform.is_equal_approx(original_pose), "Reset restores the default camera")
	for at in 5: check_guide(screen, at)
	for seat in 2:
		for entry in screen.hand_meshes[seat]:
			var available: bool = seat == 0 and screen.location_rects.keys().any(
				func(at): return screen.rules.can_place_order(0,entry.action,at))
			check(entry.mesh.has_node("SelectionFX") == available, "Only legal local hand actions glow")
	var action: String = screen.hand_meshes[0][0].action
	var held = screen.hand_meshes[0][0].mesh
	var held_fx = held.get_node("SelectionFX")
	check_print_edge(held, held_fx._ink)
	var half_size: Vector2 = held_fx._ink.get_shader_parameter("half_size")
	var rim_size: Vector2 = held_fx.mesh.size * half_size / (half_size + Vector2.ONE * 25.0)
	check(rim_size.is_equal_approx(Stock.FACE_SIZE) and held_fx.position.y > Stock.CARD_THICKNESS * 0.5, "Rim follows physical print size and height")
	var trail = held_fx._wake
	check(is_instance_valid(trail) and trail.emitting, "The rim emits before pickup")
	check(trail.process_material.get_shader_parameter("tabletop_flow") == true, "Selection has no permanent upward draft")
	check(trail.process_material.get_shader_parameter("cover_count") > 0, "Overlapping hand cards mask the buried edge")
	var quiet: float = trail.process_material.get_shader_parameter("emission")
	tuning.pages.current_tab = 3
	for setting in Feel.SELECTION:
		check(not tuning._sliders[setting].tooltip_text.is_empty(), "Selection setting explains " + setting)
	tuning._sliders.fade_in_ms.value = 0
	tuning._sliders.fade_out_ms.value = 0
	var fx_class = preload("res://map/selection_fx.gd")
	check(fx_class.advance_fade(0.0,true,0.01) == 1.0 and fx_class.advance_fade(1.0,false,0.01) == 0.0,"Zero duration is immediate")
	tuning._sliders.fade_in_ms.value = 400
	tuning._sliders.fade_out_ms.value = 800
	check(is_equal_approx(fx_class.advance_fade(0.0,true,0.2),0.5) and is_equal_approx(fx_class.advance_fade(1.0,false,0.2),0.75),"Independent glow timings")
	for setting in ["swirl_drift","swirl_pulse"]:
		tuning._sliders[setting].value = 0.0
		await process_frame
		await process_frame
		check(trail.process_material.get_shader_parameter(setting) == 0.0, "F6 adjusts " + setting)
	tuning._reset()
	check(Feel.values.fade_in_ms == Feel.SELECTION.fade_in_ms and Feel.values.fade_out_ms == Feel.SELECTION.fade_out_ms, "Glow timings reset to the saved F6 preset")
	var guide = screen._make_guide(screen, 1, false)
	await create_timer(0.18).timeout
	var dust = guide._wake
	check(dust.process_material.shader == trail.process_material.shader, "Guides and cards share a sand simulation")
	var field_quiet: float = dust.process_material.get_shader_parameter("emission")
	guide.set_targeted(true)
	await create_timer(0.18).timeout
	check(dust.process_material.get_shader_parameter("emission") > field_quiet, "A targeted battlefield brightens")
	var old_field: float = Feel.values.field_sand
	Feel.values.field_sand = 0.0
	await process_frame
	await process_frame
	check(not is_instance_valid(dust) and guide.visible and trail.emitting, "Disabling field sand preserves the rim and card grains")
	Feel.values.field_sand = old_field
	guide.queue_free()
	var preview = screen.hover_preview
	var field = screen.field_cards[1].mesh
	preview.view.present(field, Rect2(120,110,360,240),false)
	await create_timer(0.40).timeout
	preview.pickup()
	screen.drag_mesh = held
	await create_timer(0.2).timeout
	check(preview.view.visible and preview.view._leaving and is_instance_valid(preview.view.departing), "Pickup erodes a visible preview into sand")
	check(held_fx.visible and held_fx._strength > 1.0, "A held card stays lit and sheds sand")
	check(held_fx._wake == trail and trail.emitting, "Pickup preserves existing grains")
	check(trail.process_material.get_shader_parameter("emission") > quiet, "A held card sheds more grains than idle")
	check(trail.process_material.get_shader_parameter("cover_count") == 0, "Held grains clear the lower fan")
	screen.pointer += Vector2(100, 0)
	# Timer completion is after processing. Let the wind tracker sample once.
	await process_frame
	await process_frame
	var breeze: Vector2 = screen.hover_preview.view.wind.velocity * screen.hover_preview.tuning.timings.cursor_force
	check(breeze.length() > 0 and breeze.is_equal_approx(trail.process_material.get_shader_parameter("breeze")),
		"Dragging uses the full Mirage pointer impulse")
	var rest: Vector3 = held.global_position
	held.global_position += Vector3.RIGHT * 0.5
	await process_frame
	check(trail.process_material.get_shader_parameter("travel").length() > 0.0, "Movement reaches the rim simulation")
	var forward: Vector2 = trail.process_material.get_shader_parameter("wake_velocity")
	check(forward.x > 0.0 and trail.process_material.get_shader_parameter("wake_extent").y > 10.0,
		"Airflow uses the moving card's width without pointer motion")
	held.global_position = rest
	await process_frame
	var reverse: Vector2 = trail.process_material.get_shader_parameter("wake_velocity")
	check(reverse.x < 0.0, "Reversing the card turns the airflow")
	screen.drag_mesh = null
	await create_timer(0.2).timeout
	var residual: Vector2 = trail.process_material.get_shader_parameter("wake_velocity")
	check(residual.x < 0.0 and residual.length() < reverse.length(), "Current decays after release")
	check(held_fx._wake == trail and trail.emitting, "Cancel returns to a live rim")
	check(trail.process_material.get_shader_parameter("travel") == Vector2.ZERO, "Cancel stops shedding from speed")
	screen._choose_order(action, 0)
	await create_timer(0.04).timeout
	var fading = screen.hand_meshes[0][1].mesh.get_node_or_null("SelectionFX")
	if fading:
		check(fading._fade > 0.0 and fading._fade < 1.0, "Non-selected cards fade out gradually")
	await create_timer(0.34).timeout
	check(is_instance_valid(trail) and not trail.emitting, "Rebuilt hand leaves detached grains to fade")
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
	var released = destination._wake
	tuning._sliders.fade_out_ms.value = 700
	screen._cancel_order_choice()
	check(not released.emitting, "Deselect immediately stops destination emission")
	await process_frame
	await process_frame
	check(screen.choice_guides.is_empty(), "Cancel clears destinations")
	check(is_instance_valid(destination) and destination._fade < 1.0, "Cancelled guides fade after input is removed")
	for entry in screen.hand_meshes[0]:
		var rim = entry.mesh.get_node_or_null("SelectionFX")
		if rim: check(rim.visible, "Cancel relights the hand")
	screen.render()
	await create_timer(0.2).timeout
	check(is_instance_valid(destination) and destination.visible and destination._fade > 0.0 and destination._fade < 1.0,"Destination fades through redraw")
	await create_timer(0.55).timeout
	check(not is_instance_valid(destination), "Guide is freed after fading")
	tuning._reset()
	check(is_instance_valid(released) and not released.emitting, "Detached grains finish after the outline fades")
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
	await create_timer(0.3).timeout
	check(not is_instance_valid(released), "Spent battlefield grains are freed")
	if failures == 0: print("PASS: selection eligibility, hidden orders and live shader controls")
	quit(1 if failures else 0)
