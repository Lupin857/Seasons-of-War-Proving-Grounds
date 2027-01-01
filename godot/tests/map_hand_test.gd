extends SceneTree

# Drive the viewport's real drag forwarding, including cancellation notifications.
const Lab = preload("res://map_lab/map_lab.tscn")
const Feel = preload("res://map/feel.gd")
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
	for y in [0.3, 0.15, 0.5]:
		for x in [0.5, 0.25, 0.75, 0.1, 0.9]:
			var point := quad[0].lerp(quad[1], x).lerp(quad[3].lerp(quad[2], x), y)
			if not screen.get_viewport_rect().has_point(point): continue
			var hit = screen._front_card(point)
			if hit and hit.card == card: return point
	return Vector2.ZERO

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
	var tuning = screen.hover_preview.tuning
	var motion = preload("res://game_motion.gd")
	var animated: bool = not motion.skip_visuals()
	motion.preview.animations = false
	tuning._sliders.board_scale.value = 100.
	tuning._sliders.side_inset.value = 0.
	tuning._apply_camera()
	await process_frame
	var full_width: float = screen.tabletop.card_size.x
	var full_span: float = screen.tabletop.span.x
	tuning._sliders.board_scale.value = 85.
	tuning._sliders.side_inset.value = 2.5
	tuning._apply_camera()
	await process_frame
	check(absf(screen.tabletop.card_size.x/full_width-.85)<.001,"Camera pulls back without resizing stock")
	check(absf(screen.tabletop.span.x/full_span-.95)<.001,"Equal side insets preserve the centered map")
	for entry in screen.hand_meshes[0]:
		check(visible_point(entry.mesh) != Vector2.ZERO,"Pulled-back hand remains pickable")
	tuning._sliders.board_scale.value = tuning.CAMERA.board_scale
	tuning._sliders.side_inset.value = tuning.CAMERA.side_inset
	for facing in [0,100,65]:
		tuning._sliders.hand_face.value = facing
		tuning._apply_camera()
		await process_frame
		var cam: Camera3D = screen.table.cam
		for entry in screen.hand_meshes[0]:
			var normal: Vector3 = entry.mesh.global_basis.y.normalized()
			check(is_equal_approx(normal.angle_to(Vector3.UP),Vector3.UP.angle_to(cam.global_basis.z)*facing*0.01),"Fan faces camera by the requested fraction")
			check(visible_point(entry.mesh) != Vector2.ZERO,"Tilted hand remains pickable")
	tuning._sliders.hand_face.value = tuning.CAMERA.hand_face
	tuning._apply_camera()
	motion.preview.animations = animated
	var hand: Array = screen.hand_meshes[0]
	var poses := []
	for entry in hand:
		poses.append(entry.mesh.global_transform)
		check(visible_point(entry.mesh) != Vector2.ZERO, "Each order has an exposed hit area")
	var board_poses := {}
	for hit in screen.card_hits:
		if not hit.card.has_meta("hand_slot"):
			board_poses[hit.card] = hit.card.global_transform
	var middle: MeshInstance3D = hand[1].mesh
	var point := visible_point(middle)
	mouse(point, false, true)
	await create_timer(0.25).timeout
	check(screen._front_card(point).card == middle, "Stationary pointer keeps the same order")
	check(hand[0].mesh.global_position.x < poses[0].origin.x and hand[2].mesh.global_position.x > poses[2].origin.x, "Hand spreads on both sides")
	var center: Vector2 = screen.table.cam.unproject_position(middle.global_position)
	check(center.y < hand[1].rect.get_center().y, "Hovered order slides forward")
	for mesh in board_poses:
		check(mesh.global_transform.is_equal_approx(board_poses[mesh]), "Hand hover leaves board pieces in place")
	for index in [2, 1, 0]:
		mouse(hand[index].rect.get_center(), false, true)
		await create_timer(0.055).timeout
		check(screen._front_card(screen.pointer).card == hand[index].mesh, "Switching order keeps the intended slot")
		for i in hand.size():
			var pose: Transform3D = hand[i].mesh.global_transform
			check(absf(pose.basis.y.dot(pose.origin - poses[i].origin)) < 0.0001 and pose.basis.is_equal_approx(poses[i].basis), "Each order keeps its original layer during the spread")
	mouse(Vector2(96,340), false, true)
	await create_timer(0.8).timeout
	for i in hand.size():
		check(hand[i].mesh.global_transform.is_equal_approx(poses[i]), "Fan returns to its resting pose")
	var card: MeshInstance3D = hand[0].mesh
	var state = screen.rules.state
	var slots: int = state.board.stacks[0].size()
	var orders: Dictionary = state.players[0].orders.duplicate()
	for attempt in ["invalid", "escape", "fast", "valid"]:
		tuning._sliders.order_cancel_ms.value = {"escape":600.0, "fast":100.0}.get(attempt, Feel.MOTION.order_cancel_ms)
		if attempt == "valid":
			tuning._sliders.order_distance_ms.value = 0
			tuning._sliders.order_flight_ms.value = 640
			tuning._sliders.order_flip_delay_ms.value = 160
			tuning._sliders.order_flip_ms.value = 260
			tuning._sliders.order_reflow_ms.value = 180
		var start := visible_point(card)
		var end: Vector2 = screen.field_cards[0].rect.get_center() if attempt == "valid" else Vector2(96, 340)
		mouse(start, false, true)
		mouse(start, true)
		mouse(start + Vector2.UP * 24, true, true)
		mouse(end, true, true)
		await create_timer(0.45).timeout
		check(root.gui_is_dragging() and screen.drag_mesh == card, "Dragging the intended order during " + attempt)
		for entry in hand.slice(1):
			var quad: PackedVector2Array = screen.table._face_quad(entry.mesh.global_transform)
			check(minf(quad[0].y, quad[1].y) > screen.size.y * 0.90 and maxf(quad[0].y, quad[1].y) < screen.size.y, "Other orders retract to show only titles")
		if attempt == "escape":
			var escape := InputEventKey.new()
			escape.keycode = KEY_ESCAPE
			escape.pressed = true
			root.push_input(escape, true)
		mouse(end, false)
		if attempt == "valid":
			await create_timer(0.09).timeout
			check(card.global_basis.y.y > 0,"Order stays face up until flip start")
			await create_timer(0.39).timeout
			check(screen.placing_order and card.global_basis.y.y < 0,"Order finishes turning before flight ends")
			await create_timer(0.23).timeout
			check(not screen.placing_order and screen.resolving_motion,"Hand closes after landing")
		if attempt != "valid":
			var neighbor: MeshInstance3D = hand[1].mesh
			var retracted: Vector2 = screen.table.cam.unproject_position(neighbor.global_position)
			var midpoint: float = Feel.values.order_cancel_ms * 0.0005
			await create_timer(midpoint).timeout
			var rising: Vector2 = screen.table.cam.unproject_position(neighbor.global_position)
			check(screen.has_meta("returning_hand") and card.has_meta("returning_to_slot"), "Return still in flight")
			check(rising.y < retracted.y - 1.0, "Hand rises while the dragged order is in flight")
			var home_x: float = hand[1].rect.get_center().x
			check(home_x < rising.x and rising.x < retracted.x - 1.0, "Neighbor closes the slot gradually as the hand rises")
			screen._choose_order(hand[1].action, 1)
			check(screen.choice.is_empty(), "Cannot restart selection mid-return")
		await create_timer(1.2).timeout
		check(not screen.has_meta("returning_hand"), "Return cleanup after " + attempt)
		check(not root.gui_is_dragging() and screen.drag_mesh == null, "Drag cleanup after " + attempt)
		if attempt != "valid":
			check(state.active == 0 and state.players[0].orders == orders and state.board.stacks[0].size() == slots, "Cancellation preserves the turn")
			for i in hand.size():
				check(hand[i].mesh.global_transform.is_equal_approx(poses[i]), "Restored hand pose after " + attempt)
	check(state.active == 1 and state.board.stacks[0].size() == slots + 1, "One order landed")
	check(screen.hand_meshes[0].size() == poses.size() - 1, "One order left the hand")
	for entry in screen.hand_meshes[0]:
		check(visible_point(entry.mesh) != Vector2.ZERO, "Remaining orders return after placement")
	if failures == 0: print("PASS: Map planning hand drag, cancellation and placement")
	quit(1 if failures else 0)
