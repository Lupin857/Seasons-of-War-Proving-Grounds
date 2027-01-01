extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Motion = preload("res://game_motion.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)

func _initialize():
	call_deferred("_run")

func _run():
	Motion.preview["animations"] = false
	root.size = Vector2i(1440, 810)
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	root.content_scale_size = Vector2i(1440, 810)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	await process_frame
	var screen = app.map_screen
	screen.render()
	screen.pending_ai = true
	check(screen.get_script() == preload("res://map_screen.gd"), "Lab runs the actual Map screen")
	check(screen.on_map and screen.fixture, "Desktop fixture uses the tabletop at %s (preset %s)" % [screen.rendered_size, screen.fixture])
	var art = screen.tabletop.materials
	check(art.paper.resource_path.ends_with("/parchment-warm.png") and art.wood.resource_path.ends_with("/walnut.png"), "Map loads its bundled tabletop")
	check(art.cloth.resource_path.ends_with("/blue-mat.png") and art.rival_cloth.resource_path.ends_with("/red-mat.png"), "Each seat uses its own mat")
	var game = screen.rules
	check(game.state.phase == "planning" and game.state.round_number == 2, "The lab starts in planning")
	check(screen.hand_meshes[0].size() == 4 and game.at(0, 0).size() == 3, "Seeded orders and units use real rosters")
	var field: MeshInstance3D = screen.field_cards[1].mesh
	var home := field.global_transform
	var ink := field.get_surface_override_material(0)
	var shadows := field.cast_shadow
	var hit = screen._front_card(screen.field_cards[1].rect.get_center())
	check(hit.has_meta("mirage"), "Battlefield allows hover")
	hit.pressed.emit()
	check(field.get_surface_override_material(0) == ink, "The battlefield keeps its lit print")
	check(game.state.board.fields[1].art.contains("dec22") and "at most 2 units" in game.state.board.fields[1].effect, "The Ribs uses the December print and rule")
	check(field.global_transform.is_equal_approx(home) and field.cast_shadow == shadows, "Click keeps battlefield and shadows in place")
	screen._unit_click(game.at(1, 1)[0], 1)
	check(not is_instance_valid(screen.board_fan), "The opposing army stays hidden")
	screen._unit_click(game.at(0, 0)[0], 0)
	check(is_instance_valid(screen.board_fan) and screen.board_fan.cards.size() == 3, "The player's stack uses the game pile fan")
	for i in 12:
		if screen.board_fan.ready_for_input: break
		await process_frame
	var owned = screen.board_fan.cards[0].node
	check(screen.card_hits.any(func(h): return h.card == owned and not h.has_meta("mirage")), "Pile cards are read directly")
	screen.render()
	for cancel in ["escape", "invalid"]:
		var order = screen.hand_meshes[0][0]
		var order_hit = screen.card_hits.filter(func(h): return h.card == order.mesh)[0]
		order_hit.pressed.emit()
		for i in 5: await process_frame
		check(screen.choice == "Shop", "Click can select a destination")
		if cancel == "escape":
			var escape := InputEventKey.new()
			escape.keycode = KEY_ESCAPE
			escape.pressed = true
			root.push_input(escape, true)
		else:
			screen._location_click(2)
		for i in 5: await process_frame
		check(screen.choice.is_empty() and game.state.active == 0, "Cancelled order choice preserves priority")
		for entry in screen.hand_meshes[0]:
			check(entry.mesh.global_transform.is_equal_approx(screen.table._rest_pose(entry.mesh)), "Hand returns from destination selection")
	screen._drop(2, {"kind":"order", "action":"Produce"})
	for i in 60:
		if not screen.placing_order: break
		await process_frame
	check(game.state.active == 1 and game.state.board.stacks[2].back().action == "Produce", "A drop spends an order and passes priority")
	check(game.place_order(1, "Produce", 4) and game.place_order(0, "Shop", 3) and game.place_order(1, "Produce", 4), "Complete planning")
	screen.render()
	check(game.state.phase == "resolve" and game.reveal(3), "Planning continues to resolution")
	screen.render()
	check(game.state.phase == "shop" and game.draw_units(0, 1) and game.draw_units(0, 1), "The same match continues to a playable shop")
	screen._reset_fixture(true)
	check(screen.rules != game and screen.rules.at(0, 0).size() == 5, "Restart creates a separate crowded match")
	var state = screen.rules.state
	for i in 4: screen.rules.add_unit(1, "Slinger", 1)
	state.phase = "resolve"
	for location in 5:
		var stack: Array = state.board.stacks[location]
		stack.clear()
		for i in (8 if location < 3 else 4):
			stack.append({"seat":i % 2 if location < 3 else location - 3, "action":"Produce", "at":location})
	screen.render()
	for site in 5:
		for i in screen.order_meshes[site].size():
			var mesh = screen.order_meshes[site][i]
			var quad = screen.table._face_quad(mesh.global_transform)
			var exposed := false
			for y in [0.05, 0.95, 0.5, 0.1, 0.9]:
				for x in [0.5,0.8,0.2,0.95]:
					var pos: Vector2 = quad[0].lerp(quad[1],x).lerp(quad[3].lerp(quad[2],x),y)
					if not screen.get_viewport_rect().has_point(pos): continue
					var hit_at = screen._front_card(pos)
					if hit_at and hit_at.card == mesh:
						check(hit_at.has_meta("mirage") == (state.board.stacks[site][i].seat == 0), "Order privacy")
						exposed = true
						break
				if exposed: break
			check(exposed, "Exposed order at site %d index %d" % [site,i])
	if failures == 0: print("PASS: Map Lab runs the live Map screen, previews, orders and market")
	quit(1 if failures else 0)
