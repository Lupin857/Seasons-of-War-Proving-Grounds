extends SceneTree

# Exercise hover through the viewport so occlusion and drag forwarding remain active.
const Lab = preload("res://map_lab/map_lab.tscn")
var failures := 0
var screen

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", detail)

func mouse(at: Vector2, pressed: bool, moving := false) -> void:
	var event: InputEventMouse
	if moving:
		event = InputEventMouseMotion.new()
		event.relative = at - screen.pointer
	else:
		event = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(event, true)

func visible_point(card: MeshInstance3D) -> Vector2:
	var quad: PackedVector2Array = screen.table._face_quad(card.global_transform)
	for y in [0.3, 0.15, 0.5, 0.95, 0.05, 0.9]:
		for x in [0.5, 0.25, 0.75, 0.1, 0.9]:
			var point := quad[0].lerp(quad[1], x).lerp(quad[3].lerp(quad[2], x), y)
			if not screen.get_viewport_rect().has_point(point): continue
			var hit = screen._front_card(point)
			if hit and hit.card == card: return point
	return Vector2.ZERO

func check_light_controls(tuning) -> void:
	var pages: TabContainer = tuning.pages
	pages.current_tab = pages.get_tab_idx_from_control(pages.get_node("Lighting"))
	var saved: Dictionary = tuning.current_settings()
	check(saved.size() == tuning.LIGHT_OPTIONS.size(), "Lighting settings cover every F6 lighting slider")
	tuning._sliders.light_ssao_radius.value = .235
	tuning._sliders.light_resolution.value = 1.
	for i in tuning.EFFECT_VIEWS.size():
		tuning._compare_effects(i)
		var selected: String = tuning.EFFECT_VIEWS.values()[i]
		for switch_key in tuning.EFFECT_SWITCHES:
			check(bool(tuning.lighting[switch_key]) == (selected == "all" or selected == switch_key),"Compare effect " + switch_key)
		check(tuning.lighting.light_ssao_radius == .235 and tuning.lighting.light_resolution == 1., "Effect comparisons preserve tuning")
	check(JSON.parse_string(tuning.tab_note().trim_prefix("Oasis Lighting ")) == tuning.lighting, "Lighting Send retains all settings")
	tuning._balanced_board()
	check(tuning.lighting.light_probe and not tuning.lighting.light_ssil and tuning.lighting.light_bias == 1.5 and tuning.lighting.light_soft_blur == .5 and is_equal_approx(tuning.lighting.light_fabric_weave,.15),"Balanced board")
	tuning._reset()
	check(tuning.current_settings() == saved, "Lighting reset restores exact defaults")

func _run() -> void:
	root.size = Vector2i(1440, 810)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	await create_timer(0.5).timeout
	var preview = screen.hover_preview
	var tuning = preview.tuning
	check(tuning.timings == {"hover":150, "shimmer":175, "reveal":165, "sand":150, "dismiss": 645, "switch":80, "parallax":1.5, "inspector_tilt":6.0, "gap":24, "table_tilt":1.5, "linger":3000, "gold_time":525, "wind":1.0, "cursor_force":1.35, "cursor_radius":120, "turbulence":0.35, "density":2.7}, "Mirage defaults")
	if OS.is_debug_build() or OS.has_feature("oasis_playtest"):
		key(KEY_F6)
		await process_frame
		var sliders := tuning.find_children("*", "HSlider", true, false) as Array
		var feel = preload("res://map/feel.gd")
		var expected: int = tuning.DEFAULTS.size() + tuning.SHOP.size() + feel.values.size() + tuning.CAMERA.size() + tuning.BATTLE.size() + tuning.opening.size() + tuning.STANDARD_OPTIONS.size() + (tuning.finishes.size() - 1) + tuning.LIGHT_OPTIONS.size() + 1 # Opening timeline
		for key in tuning.ATTACK:
			if not key.ends_with("_on"): expected += 1
		for control in sliders:
			check(not control.tooltip_text.is_empty(), "Slider help " + str(control.get_path()))
			if tuning.attack_rows.is_ancestor_of(control): expected += 1
		check(sliders.size() == expected and sliders[0].is_visible_in_tree(), "F6 exposes every setting")
		if not sliders.is_empty():
			check_light_controls(tuning)
			tuning.pages.current_tab = 7
			var previous_motion: Dictionary = feel.values.duplicate()
			check(tuning.attack_sliders.size() == tuning.ATTACK.size(),"Every attack setting has a control")
			for key in tuning.ATTACK:
				var widget: Control = tuning.attack_sliders[key]
				if widget is CheckButton:
					widget.button_pressed = not widget.button_pressed
					check(tuning.current_settings()[key] == int(widget.button_pressed),"Numeric switch " + key)
				elif widget is HSlider:
					check(is_equal_approx(widget.value,tuning.ATTACK[key]),"Saved value within limits for " + key)
					widget.value = widget.max_value if widget.value == widget.min_value else widget.min_value
					check(is_equal_approx(tuning.current_settings()[key],widget.value),"Attack slider " + key)
			check(feel.values == previous_motion,"Attack does not change Card Motion")
			tuning._reset()
			check(tuning.current_settings() == tuning.ATTACK,"Reset restores all attack values")
			tuning.pages.current_tab = 6
			tuning._sliders.step_pause_ms.value = 1250
			check(tuning.current_settings().size() == tuning.BATTLE.size() and tuning.current_settings().step_pause_ms == 1250, "Battle tab sends only its own settings")
			tuning._reset()
			check(tuning.battle == tuning.BATTLE, "Battle reset restores saved settings")
			tuning.pages.current_tab = 0
			sliders[0].value = 300
			check(tuning.timings.hover == 300, "Slider adjusts live hover delay")
			sliders[0].value = 150
			tuning._sliders.gap.value = 52
			tuning._sliders.table_tilt.value = 2.4
			check(tuning.timings.gap == 52 and is_equal_approx(tuning.timings.table_tilt, 2.4), "Adjust gap and tabletop tilt")
			tuning._sliders.inspector_tilt.value = 7.3
			check(is_equal_approx(tuning.timings.inspector_tilt, 7.3) and tuning.timings.parallax == 1.5, "Inspector tilt is independent")
			tuning._sliders.cursor_force.value = 0.0
			check(tuning.timings.cursor_force == 0.0, "Cursor influence can be disabled")
			tuning.pages.current_tab = 1
			for setting in tuning.SAND_LIMITS:
				tuning._sliders[setting].value = tuning.SAND_LIMITS[setting]
				check(tuning.timings[setting] == tuning.SAND_LIMITS[setting], "Adjust preview " + setting)
			tuning._reset()
			check(is_equal_approx(tuning.timings.cursor_force, tuning.DEFAULTS.cursor_force), "Cursor influence resets")
			check(is_equal_approx(tuning.timings.inspector_tilt,7.3), "Sand reset preserves Hover")
			tuning.pages.current_tab = 0
			tuning._reset()
			check(tuning.timings == tuning.DEFAULTS, "Preview settings reset after maximum sand values")
			tuning.pages.current_tab = 2
			tuning._sliders.deal.value = 400
			check(tuning.shop.deal == 400,"Shop timings are live")
			tuning._reset()
			check(tuning.shop == tuning.SHOP,"Shop reset restores deal timing")
			tuning.pages.current_tab = 3
			tuning._sliders.glow.value = 0.5
			for setting in ["wake_force", "wake_curl", "wake_scale", "wake_ms"]:
				tuning._sliders[setting].value = tuning.CONTROLS[setting][2]
				check(feel.values[setting] == tuning.CONTROLS[setting][2], "Adjust " + setting)
			tuning.pages.current_tab = 4
			tuning._sliders.drag_tilt.value = 12
			check(feel.values.glow == 0.5 and feel.values.drag_tilt == 12, "Live selection and motion controls")
			tuning._reset()
			check(feel.values.glow == 0.5 and feel.values.drag_tilt == 24, "Motion reset is isolated")
			tuning.pages.current_tab = 3
			tuning._reset()
			check(feel.values == feel.SELECTION.merged(feel.MOTION), "Restore all defaults")
		key(KEY_F6)
		await process_frame
		check(sliders.is_empty() or not sliders[0].is_visible_in_tree(), "F6 closes controls")
	var field: MeshInstance3D = screen.field_cards[1].mesh
	check(not screen.card_hits.is_empty(), "Physical targets present")
	for hit in screen.card_hits:
		check(hit.self_modulate.a == 0.0, "Hit regions cannot draw a rectangular button over a lifted card")
	var home := field.global_transform
	await hover(field, true, "Public battlefield")
	check(home.is_equal_approx(field.global_transform), "Preview keeps battlefield in place")
	check(preview.tilt == Vector2.ZERO and screen._front_card(screen.pointer).card == field, "Battlefield remains fixed beneath orders")
	preview.reset()
	for bounds in [Vector2(3440,1377), Vector2(1440,810), Vector2(390,844)]:
		for side in [0.2, 0.8]:
			var area := Rect2(Vector2(bounds.x * side - 40, bounds.y - 90), Vector2(80,110))
			var rect: Rect2 = preview._beside(area, bounds, 0.72)
			check(Rect2(Vector2.ZERO, bounds).encloses(rect), "Preview stays on screen")
			check(is_equal_approx(rect.position.x - area.end.x if side < 0.5 else area.position.x - rect.end.x, 24.0), "Preview sits beside source toward center")
	var own: MeshInstance3D = screen.unit_visuals[screen.rules.at(0,0).back().id].mesh
	var rival: MeshInstance3D = screen.unit_visuals[screen.rules.at(1,1)[0].id].mesh
	var lower: MeshInstance3D = screen.unit_visuals[screen.rules.at(0,0)[0].id].mesh
	var lower_home := lower.global_transform
	await hover(lower, true, "Covered unit")
	check(preview.tilt == Vector2.ZERO and lower.global_transform.is_equal_approx(lower_home), "Covered unit stays still")
	var own_home := own.global_transform
	await hover(own, true, "Own face-down unit")
	check(own.global_transform.is_equal_approx(own_home) and preview.tilt.length() > 0, "Exposed unit tilts without moving its slot")
	check(own.get_surface_override_material(0).get_shader_parameter("print_art") == load(screen.CardBacks.UNIT), "Private peek leaves physical card face down")
	screen._unit_click(screen.rules.at(0,0).back(), 0)
	check(preview.view._leaving and not is_instance_valid(preview.current), "Pile opening releases the approved preview")
	var pile = screen.board_fan
	check(pile.cards[0].node.global_basis.y.dot(screen.table.cam.global_basis.z) < 0, "Pile starts on the physical back")
	await create_timer(0.18).timeout
	check(preview.view.visible and preview.view._effect.get_shader_parameter("drift") > 0.0 and is_instance_valid(preview.view.departing), "Erosion continues while the pile opens")
	await create_timer(0.62).timeout
	check(pile.ready_for_input and not preview.view.visible, "Stationary pointer cannot reopen preview during inspection")
	var neighbor = pile.cards[1].node
	var home_x: float = screen.table.cam.unproject_position(neighbor.global_position).x
	await hover(pile.cards[0].node, false, "Inspector")
	check(not preview.view.visible and preview.tilt.length() > 0, "Inspector tilts without a second print")
	await sweep(pile.cards[0].node, "Inspector")
	check(screen.table.cam.unproject_position(neighbor.global_position).x > home_x + 5, "Inspector opens space for the hovered print")
	await cross_gap(pile.cards[0].node, neighbor, "Inspector")
	mouse(Vector2(96,340), false, true)
	await create_timer(0.8).timeout
	check(preview.settling.is_empty(), "Inspector finishes easing back to rest")
	check(neighbor.global_transform.is_equal_approx(neighbor.get_meta("slot_pose")), "Inspector settles after hover")
	await screen._close_map_pile()
	check(not preview.view.visible, "Pile dismissal clears the preview immediately")
	await hover(rival, false, "Rival unit")
	check(preview.tilt == Vector2.ZERO, "Rival hover clears tilt")
	await hover(screen.order_tops[0].mesh, false, "Rival order")
	await hover(screen.order_meshes[0][0], true, "Own buried order")
	# Let this print finish revealing so the test exercises full erosion.
	await create_timer(0.15).timeout
	check(preview.tilt == Vector2.ZERO, "Buried order cannot tilt through the top card")
	var order: MeshInstance3D = screen.hand_meshes[0][0].mesh
	await hover(order, false, "Planning hand")
	check(preview.view._leaving and preview.current == null, "Previous order dissolves over the hand without opening another preview")
	await create_timer(0.25).timeout
	check(not preview.view.visible and preview.tilt.length() > 0, "Hand tilts without a second print")
	await sweep(order, "Hand")
	await cross_gap(order, screen.hand_meshes[0][1].mesh, "Hand")
	var orders: Dictionary = screen.rules.state.players[0].orders.duplicate()
	var start: Vector2 = screen.pointer
	mouse(start, true)
	mouse(start + Vector2.UP * 24, true, true)
	mouse(visible_point(field), true, true)
	await create_timer(0.4).timeout
	check(root.gui_is_dragging() and not is_instance_valid(preview.current), "Dragging across a battlefield hides the preview")
	key(KEY_ESCAPE)
	mouse(Vector2(96,340), false)
	await create_timer(1.2).timeout
	check(not root.gui_is_dragging() and screen.rules.state.players[0].orders == orders, "Cancel preserves orders")
	check(not preview.view.visible and preview.resume_from != Vector2.INF, "Cancel waits for fresh pointer movement")
	await hover(order, false, "Hand after cancel")
	start = screen.pointer
	mouse(start, true)
	mouse(start + Vector2.UP * 24, true, true)
	mouse(Vector2(96,340), true, true)
	await process_frame
	mouse(Vector2(96,340), false)
	await create_timer(1.2).timeout
	check(not preview.view.visible and preview.resume_from != Vector2.INF and screen.rules.state.players[0].orders == orders, "Failed drop suppresses previews until fresh motion")
	await hover(field, true, "Board after failed drop")
	var produce: MeshInstance3D = screen.hand_meshes[0].filter(func(entry): return entry.action == "Produce")[0].mesh
	start = visible_point(produce)
	var destination: Vector2 = screen.field_cards[2].rect.get_center()
	mouse(start, false, true)
	mouse(start, true)
	mouse(start + Vector2.UP * 24, true, true)
	mouse(destination, true, true)
	await create_timer(0.35).timeout
	check(screen.drag_guides.size() == 4 and screen.hovered_destination == 2 and not screen.drag_guides.has(4), "Produce highlights all fields and own base")
	mouse(destination, false)
	await create_timer(1.2).timeout
	check(screen.rules.state.board.stacks[2].size() == 1, "Produce placed at a battlefield")
	if screen.order_tops.has(2):
		await hover(screen.order_tops[2].mesh, true, "Own placed Produce")
		check(preview.current != null and preview.current.get_meta("mirage").art == screen.OrderPrints.face(0, "Produce"), "Private preview matches Produce")
	if failures == 0: print("PASS: Mirage controls, private visibility and drag cancellation")
	quit(1 if failures else 0)

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)

func hover(card: MeshInstance3D, allowed: bool, detail: String) -> void:
	var point := visible_point(card)
	check(point != Vector2.ZERO, detail + " has exposed area")
	mouse(point, false, true)
	await create_timer(0.45).timeout
	var hit = screen.hover_preview.current
	if allowed:
		check(is_instance_valid(hit) and hit.card == card, detail + " is previewed")
	else:
		check(not is_instance_valid(hit), detail + " remains hidden")

func sweep(card: MeshInstance3D, label: String) -> void:
	var preview = screen.hover_preview
	await create_timer(0.35).timeout # Let the slower fan spring settle before measuring the pivot.
	var quad: PackedVector2Array = screen.table._face_quad(card.global_transform)
	var left := quad[0].lerp(quad[3], 0.5)
	var right := quad[1].lerp(quad[2], 0.5)
	var normals := PackedVector3Array()
	var center: Vector2 = screen.table.cam.unproject_position(card.global_position)
	for fraction in [0.1, 0.9]:
		mouse(left.lerp(right, fraction), false, true)
		await create_timer(0.24).timeout
		check(preview.tilted == card and not preview.view.visible, label + " keeps focus across the exposed print")
		var pose: Transform3D = preview._lean_pose(card, preview.tilt)
		normals.append(pose.basis.y.normalized())
		var projected: Vector2 = screen.table.cam.unproject_position(pose.origin)
		check(projected.distance_to(center) < 0.1, label + " pivots around a stationary center")
	var degrees := rad_to_deg(normals[0].angle_to(normals[1]))
	print(label, " sweep in degrees: ", degrees)
	if card.has_meta("inspector_slot"):
		check(degrees > 7.0 and degrees < 10.0, "Inspector has stronger rotation")
	else:
		check(degrees > 5.8 and degrees < 7.0, "Hand rotation at 1.5x parallax")

func cross_gap(first: MeshInstance3D, second: MeshInstance3D, label: String) -> void:
	var preview = screen.hover_preview
	var a: PackedVector2Array = screen.table._face_quad(preview._lean_pose(first, preview.tilt))
	var b: PackedVector2Array = screen.table._face_quad(second.global_transform)
	var edge := a[1].lerp(a[2], 0.30)
	var next := b[0].lerp(b[3], (edge.y - b[0].y) / (b[3].y - b[0].y))
	check(next.x > edge.x + 1.0, label + " test has a visible gap")
	var gap := edge.lerp(next, 0.5)
	var hit = screen._front_card(gap)
	check(not hit or hit.card != second, label + " does not hit the neighboring resting slot in the gap")
	mouse(gap, false, true)
	await create_timer(0.30).timeout
	check(screen.has_meta("spread_card") and screen.get_meta("spread_card") == first, label + " stays open in the gap")
	mouse(next + Vector2.RIGHT * 3, false, true)
	await create_timer(0.36).timeout
	check(preview.tilted == second, label + " changes only on the next face and stays there")
	var left: PackedVector2Array = screen.table._face_quad(first.global_transform)
	mouse(left[0].lerp(left[2], 0.5), false, true)
	await create_timer(0.36).timeout
	check(preview.tilted == first, label + " returns to the visible left card")
