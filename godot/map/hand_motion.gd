extends RefCounted

# The fan is dealt left to right, so it is the cards to the right that
# obscure the print. Keep every piece on its own layer throughout the slide.
const Feel = preload("res://map/feel.gd")
const Motion = preload("res://game_motion.gd")
const SLOT_MARGIN := 0.52
# Fraction of the return spent airborne. The whole hand is already rising
# when the returning sheet reaches its layer and the upper sheets slide over it.
const SLOT_LANDING := 0.64

# The same spacing, yaw and curve drive the planning and market hands.
static func fan_layout(count: int, width: float) -> Dictionary:
	return preload("res://shop_fan.gd").fan_row(count,width,0.64,3.5,0.008,preload("res://card_shape.gd").PRINT_RATIO)

static func bind_card(hit: Control, card: MeshInstance3D, index: int, inspection := false) -> void:
	hit.set_meta("fan_card", card)
	if inspection:
		card.set_meta("inspector_slot", index)
	else:
		card.set_meta("hand_slot", index)
		card.set_meta("slot_pose", card.global_transform)

static func release_focus(screen) -> void:
	if not screen.has_meta("spread_card"): return
	var card = screen.get_meta("spread_card")
	screen.remove_meta("spread_card")
	if not is_instance_valid(card): return
	if card.has_meta("inspector_slot"):
		if _inspecting(screen): _spread_inspector(screen, -1)
	elif _available(screen, card): _spread(screen, -1)

# The gap belongs to neither card. Keep the fan open while crossing it
# without enlarging the click or drag target of either neighbor.
static func in_gap(screen, point: Vector2) -> bool:
	if not screen.has_meta("spread_card"): return false
	var card = screen.get_meta("spread_card")
	if not is_instance_valid(card): return false
	var inspector: bool = card.has_meta("inspector_slot")
	if inspector and not _inspecting(screen): return false
	var entries: Array = screen.board_fan.cards if inspector else screen.hand_meshes[0]
	var index: int = card.get_meta("inspector_slot" if inspector else "hand_slot")
	var face: PackedVector2Array = screen.table._face_quad(screen.hover_preview.visible_pose(card))
	for i in [index - 1, index + 1]:
		if i < 0 or i >= entries.size(): continue
		var other = entries[i].node if inspector else entries[i].mesh
		var adjacent: PackedVector2Array = screen.table._face_quad(screen.hover_preview.visible_pose(other))
		if absf(adjacent[0].y - face[0].y) > face[0].distance_to(face[3]) * 0.6: continue
		if Geometry2D.is_point_in_polygon(point, Geometry2D.convex_hull(face + adjacent)): return true
	return false

static func _inspecting(screen) -> bool:
	return is_instance_valid(screen.board_fan) and screen.board_fan.ready_for_input

static func focus_card(screen, card: MeshInstance3D) -> void:
	if screen.has_meta("spread_card") and screen.get_meta("spread_card") == card: return
	if card.has_meta("inspector_slot"):
		if not _inspecting(screen) or screen.hover_preview.resume_from != Vector2.INF: return
		_spread_inspector(screen, card.get_meta("inspector_slot"))
	else:
		if not _available(screen, card): return
		_spread(screen, card.get_meta("hand_slot"))
	screen.set_meta("spread_card", card)

static func _offset(size: Vector2, i: int, index: int) -> Vector2:
	if index < 0: return Vector2.ZERO
	if i == index: return Vector2(0, -Feel.values.lift * size.y)
	# Allow room for the yaw of adjacent cards and the perspective tilt.
	# This allowance ramps out with spread so zero still disables separation.
	var clearance := 0.08 * smoothstep(0.0, 0.35, float(Feel.values.spread))
	return Vector2(size.x * (Feel.values.spread + clearance if i > index else -0.30 * Feel.values.spread), 0)

static func _delay(i: int, index: int) -> float:
	if index < 0: return 0.0
	return mini(absi(i - index), 4) * Feel.values.cascade * 0.001

static func _spread_inspector(screen, index: int) -> void:
	var fan = screen.board_fan
	for i in fan.cards.size():
		var card: MeshInstance3D = fan.cards[i].node
		var goal: Transform3D = card.get_meta("slot_pose")
		var pose: Dictionary = fan.poses[i]
		# Keep each sheet at its original camera depth and move only this row.
		if index >= 0 and absf(pose.center.y - fan.poses[index].center.y) < pose.size.y * 0.5:
			var delta := _offset(pose.size, i, index)
			var depth: float = (fan.cam.global_position - goal.origin).dot(fan.cam.global_basis.z)
			goal.origin = fan.cam.project_position(pose.center + delta, depth)
		_spring(screen, card, goal, _delay(i, index))

static func _available(screen, card: MeshInstance3D) -> bool:
	return is_instance_valid(card) and card.is_visible_in_tree() and screen.is_inside_tree() \
		and screen.choice.is_empty() and not screen.placing_order and not screen.resolving_motion \
		and not screen.has_meta("returning_hand") \
		and not is_instance_valid(screen.drag_mesh) and not screen.get_viewport().gui_is_dragging() \
		and not card.has_meta("returning_to_slot") and not card.has_meta("rejection")

static func stop(screen) -> void:
	# Drag and destination selection will immediately take over the same
	# table tweens. An exit signal from the old hit target must not undo them.
	if screen.has_meta("spread_card"): screen.remove_meta("spread_card")
	if screen.has_meta("returning_hand"): screen.remove_meta("returning_hand")

static func retract(screen, played: Node3D) -> void:
	stop(screen)
	var seconds := float(Feel.values.hand_retract_ms) * 0.001
	var index: int = played.get_meta("hand_slot", -1)
	for entry in screen.hand_meshes[0]:
		var card: MeshInstance3D = entry.mesh
		if card == played: continue
		var rect: Rect2 = entry.rect
		# Preserve a card-wide opening for a cancelled order to slide into.
		var side := -1 if card.get_meta("hand_slot") < index else 1
		var center := rect.get_center()
		if index >= 0: center.x += side * rect.size.x * SLOT_MARGIN
		center.y = screen.rendered_size.y + rect.size.y * 0.30
		_slide(screen, entry, center - rect.get_center(), seconds)

# Capture by physical slot, never by name. A shop hand can contain duplicates.
static func survivors(hand: Array, played: Node3D) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	if not Motion.skip_visuals():
		for entry in hand:
			if entry.mesh != played: result.append(entry.mesh.global_transform)
	return result

# Render replaces the meshes. Restore the last visible frame synchronously,
# then settle into the freshly calculated fan on the shared return clock.
static func reflow(motion: Tween, hand: Array, poses: Array, seconds := -1.0) -> void:
	var duration: float = seconds if seconds > 0 else Feel.values.return_ms * 0.001
	for i in mini(poses.size(), hand.size()):
		var card: MeshInstance3D = hand[i].mesh
		var goal := card.global_transform
		card.global_transform = poses[i]
		motion.tween_property(card, "global_transform", goal, duration).set_delay(_delay(i,0)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

static func _half_span(pose: Transform3D) -> float:
	var size := preload("res://card_stock.gd").FACE_SIZE
	return (absf(pose.basis.x.x) * size.x + absf(pose.basis.z.x) * size.y) * 0.5

static func restore(screen, played: Node3D, motion: Tween) -> void:
	if not screen.on_map: return
	if not motion or not motion.is_valid():
		screen._restore_order_hand(played)
		return
	var token := played.get_instance_id()
	screen.set_meta("returning_hand", token)
	var seconds := float(Feel.values.return_ms) * 0.001
	# Tray purchases have no slot. Their whole hand can return directly.
	var slot: int = played.get_meta("hand_slot", -1)
	var destination: Transform3D = screen.table._rest_pose(played)
	var hand: Array = screen.hand_meshes[0]
	var gap := 0.0
	if slot >= 0 and slot+1 < hand.size():
		# Only the higher, right-hand sheets can cut through the returning
		# card. Open that group just enough for the two rotated edges.
		var neighbor: Transform3D = screen.table._rest_pose(hand[slot+1].mesh)
		gap = maxf(0.0, destination.origin.x + _half_span(destination) + _half_span(neighbor) + 0.01 - neighbor.origin.x)
	for entry in hand:
		var card: MeshInstance3D = entry.mesh
		if card == played: continue
		screen.table._stop_card_motion(card)
		var start := card.global_transform
		var goal: Transform3D = screen.table._rest_pose(card)
		var opening := gap if card.get_meta("hand_slot") > slot else 0.0
		motion.parallel().tween_method(func(t: float):
			if not is_instance_valid(card): return
			var pose := start.interpolate_with(goal,smoothstep(0.0,1.0,t))
			if opening > 0.0:
				var x := lerpf(start.origin.x, goal.origin.x + opening, smoothstep(0.0, SLOT_LANDING * 0.75, t))
				pose.origin.x = lerpf(x, goal.origin.x, smoothstep(SLOT_LANDING, 1.0, t))
			card.global_transform = goal if t >= 1.0 else pose
		,0.0,1.0,seconds)
	motion.finished.connect(func():
		if not is_instance_valid(screen) or not screen.is_inside_tree(): return
		if screen.get_meta("returning_hand", 0) != token: return
		screen.remove_meta("returning_hand")
	, CONNECT_ONE_SHOT)

static func select_card(screen, card: MeshInstance3D) -> void:
	var entry: Dictionary = screen.hand_meshes[0][card.get_meta("hand_slot")]
	_slide(screen, entry, _offset(entry.rect.size, 0, 0))

static func return_card(screen, card: MeshInstance3D) -> void:
	_spring(screen, card, screen.table._rest_pose(card), 0.0)

static func _spread(screen, index: int) -> void:
	var hand: Array = screen.hand_meshes[0]
	for i in hand.size():
		var entry: Dictionary = hand[i]
		if not _available(screen, entry.mesh): continue
		_slide(screen, entry, _offset(entry.rect.size, i, index), 0.0, _delay(i, index))

static func _slide(screen, entry: Dictionary, offset: Vector2, duration := 0.0, delay := 0.0) -> void:
	var card: MeshInstance3D = entry.mesh
	var goal: Transform3D = screen.table._rest_pose(card)
	if not offset.is_zero_approx():
		var center: Vector2 = entry.rect.get_center()
		goal.origin = screen.table._project(center + offset, goal.origin.y)
	# Retractions have a fixed deadline so they clear the board even on slow settings.
	if duration > 0.0:
		screen.table._move_card_to(card, goal, duration)
	else:
		_spring(screen, card, goal, delay)

static func spring_active(card: Node3D) -> bool:
	if not card.has_meta("table_motion") or not card.has_meta("fan_spring"): return false
	var motion: Tween = card.get_meta("table_motion")
	return motion.is_valid() and card.get_meta("fan_spring").id == motion.get_instance_id()

static func _spring(screen, card: MeshInstance3D, goal: Transform3D, delay: float) -> void:
	var velocity := Vector3.ZERO
	if spring_active(card):
		var previous: Dictionary = card.get_meta("fan_spring")
		if previous.goal.is_equal_approx(goal.origin): return
		velocity = previous.velocity
		# Never pause a card that's already moving when the pointer changes direction.
		delay = 0.0
	screen.table._stop_card_motion(card)
	var offset := card.global_position - goal.origin
	if Motion.skip_visuals() or (offset.is_zero_approx() and velocity.is_zero_approx()):
		card.global_transform = goal
		return
	var frequency: float = Feel.values.spring
	var decay: float = frequency * Feel.values.damping
	var discriminant := decay * decay - frequency * frequency
	var rate := sqrt(absf(discriminant))
	var duration := 7.5 / (decay - rate if discriminant > 0.0 else decay)
	# Register with the table so drag pickup and inspector close cancel this tween.
	var motion := Motion.tween(card)
	var state := {"id": motion.get_instance_id(), "velocity": velocity, "goal": goal.origin}
	card.set_meta("fan_spring", state)
	card.set_meta("table_motion", motion)
	motion.tween_method(func(t: float):
		# Exact damped spring solution from pickup time, stable across frame rates.
		var envelope := exp(-decay * t)
		var c := envelope
		var s := envelope * t
		if discriminant < -0.0001:
			c *= cos(rate * t)
			s = envelope * sin(rate * t) / rate
		elif discriminant > 0.0001:
			c *= cosh(rate * t)
			s = envelope * sinh(rate * t) / rate
		card.global_position = goal.origin + offset * c + (velocity + offset * decay) * s
		state.velocity = velocity * c - (velocity * decay + offset * frequency * frequency) * s
	, 0.0, duration, duration).set_delay(delay)
	motion.tween_callback(func():
		card.global_transform = goal
		card.remove_meta("fan_spring")
		card.remove_meta("table_motion"))
