extends RefCounted

# The fan is dealt left to right, so it is the cards to the right that
# obscure the print. Keep every piece on its own layer throughout the slide.
const Feel = preload("res://map/feel.gd")
const Motion = preload("res://game_motion.gd")
const SLOT_MARGIN := 0.52
const TITLE_FRACTION := 0.13
# Fraction of the return spent airborne before the sheet tucks underneath.
const SLOT_LANDING := 0.64

# The same spacing, yaw and curve drive the planning and market hands.
static func fan_layout(count: int, width: float) -> Dictionary:
	return preload("res://shop_fan.gd").fan_row(count,width,0.64,3.5,0.008,preload("res://card_shape.gd").PRINT_RATIO)

static func bind_card(hit: Control, card: MeshInstance3D, index: int, inspection := false, row: Variant = null) -> void:
	hit.set_meta("fan_card", card)
	if inspection:
		card.set_meta("inspector_slot", index)
	else:
		card.set_meta("hand_slot", index)
		if row == null: card.set_meta("slot_pose", card.global_transform)
		else: card.set_meta("formation_row",row)

# A formation has two independent hands. A hovered print can only
# displace neighbors in its own row, including when crossing the gap.
static func row_entries(screen, card: MeshInstance3D) -> Array:
	if card.has_meta("inspector_slot"): return screen.board_fan.cards
	return card.get_meta("formation_row",screen.hand_meshes[0])

static func release_focus(screen) -> void:
	if not screen.has_meta("spread_card"): return
	var card = screen.get_meta("spread_card")
	screen.remove_meta("spread_card")
	if not is_instance_valid(card): return
	if card.has_meta("inspector_slot"):
		if _inspecting(screen): _spread_inspector(screen, -1)
	elif _available(screen, card): _spread(screen, -1, row_entries(screen,card))

# The gap belongs to neither card. Keep the fan open while crossing it
# without enlarging the click or drag target of either neighbor.
static func in_gap(screen, point: Vector2) -> bool:
	if not screen.has_meta("spread_card"): return false
	var card = screen.get_meta("spread_card")
	if not is_instance_valid(card): return false
	var inspector: bool = card.has_meta("inspector_slot")
	if inspector and not _inspecting(screen): return false
	var entries := row_entries(screen,card)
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
	return is_instance_valid(screen.board_fan) and screen.board_fan.ready_for_input and not screen.board_fan.retracted

static func focus_card(screen, card: MeshInstance3D) -> void:
	if screen.has_meta("spread_card") and screen.get_meta("spread_card") == card: return
	if card.has_meta("inspector_slot"):
		if not _inspecting(screen) or screen.hover_preview.resume_from != Vector2.INF: return
		_spread_inspector(screen, card.get_meta("inspector_slot"))
	else:
		if not _available(screen, card): return
		if screen.has_meta("spread_card"):
			var previous = screen.get_meta("spread_card")
			if is_instance_valid(previous) and previous.has_meta("formation_row") and not is_same(previous.get_meta("formation_row"),row_entries(screen,card)):
				release_focus(screen)
		_spread(screen, card.get_meta("hand_slot"), row_entries(screen,card))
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
	if screen.board_access.hand_hidden(): return false
	if is_instance_valid(card) and card.has_meta("formation_row") and is_instance_valid(screen.table.map_drag_card): return false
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
	var index: int = played.get_meta("hand_slot", -1) if played else -1
	for entry in screen.hand_meshes[0]:
		var card: MeshInstance3D = entry.mesh
		if card == played: continue
		var rect: Rect2 = entry.rect
		# Preserve a card-wide opening for a cancelled order to slide into.
		var side := -1 if card.get_meta("hand_slot") < index else 1
		var center := rect.get_center()
		if index >= 0: center.x += side * rect.size.x * SLOT_MARGIN
		center.y = screen.rendered_size.y + rect.size.y * (0.30 if played else 0.5 - TITLE_FRACTION)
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
static func reflow(motion: Tween, hand: Array, poses: Array, seconds := -1.0, delay := 0.0) -> void:
	var duration: float = seconds if seconds > 0 else Feel.values.return_ms * 0.001
	for i in mini(poses.size(), hand.size()):
		var card: MeshInstance3D = hand[i].mesh
		var goal := card.global_transform
		card.global_transform = poses[i]
		motion.tween_property(card, "global_transform", goal, duration).set_delay(delay + _delay(i,0)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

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
	var seconds := Feel.return_seconds(played)
	# Tray purchases have no slot. Their whole hand can return directly.
	var slot: int = played.get_meta("hand_slot", -1)
	var destination: Transform3D = screen.table._rest_pose(played)
	var hand: Array = screen.hand_meshes[0]
	if slot >= 0 and hand.size() > 1:
		# A lowered fan also moves toward the camera. Match that displacement
		# perpendicular to the tilted prints before threading the slot.
		var normal := destination.basis.y.normalized()
		var guide: Node3D = hand[slot-1 if slot > 0 else 1].mesh
		var shift := normal.dot(guide.global_position - screen.table._rest_pose(guide).origin)
		motion.parallel().tween_method(func(t: float):
			if not is_instance_valid(played): return
			var remaining := 0.5 + cos(t * PI) * 0.5
			var offset := shift * remaining - normal.dot(played.global_position - destination.origin)
			var weight := smoothstep(SLOT_LANDING * 0.70,SLOT_LANDING,t)
			# The retracted fan may be closer to the camera than the grip.
			# Blend into its plane during approach instead of snapping on release.
			var approach := smoothstep(0., SLOT_LANDING*.35, t)
			played.global_position.y += approach * lerpf(maxf(0,offset),offset,weight) / normal.y
		,0.0,1.0,seconds)
	if slot >= 0 and slot+1 < hand.size():
		# The upper neighbor is already closing while this sheet descends.
		# Aim just left of its edge, then glide underneath it at slot depth.
		# The table writes the flight pose first on each tick of this tween.
		var neighbor: Node3D = hand[slot+1].mesh
		var progress := (1.0 - cos(SLOT_LANDING * PI)) * 0.5
		var landing := neighbor.global_transform.interpolate_with(screen.table._rest_pose(neighbor),progress)
		var tuck := maxf(0.0, destination.origin.x + _half_span(destination) + _half_span(landing) + 0.01 - landing.origin.x)
		motion.parallel().tween_method(func(t: float):
			if not is_instance_valid(played): return
			var weight := smoothstep(0.0,SLOT_LANDING * 0.8,t) * (1.0 - smoothstep(SLOT_LANDING,1.0,t))
			played.global_position.x -= tuck * weight
		,0.0,1.0,seconds)
	for entry in hand:
		var card: MeshInstance3D = entry.mesh
		if card == played: continue
		screen.table._stop_card_motion(card)
		var start := card.global_transform
		var goal: Transform3D = screen.table._rest_pose(card)
		motion.parallel().tween_property(card,"global_transform",goal,seconds).from(start).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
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

static func _spread(screen, index: int, hand: Array) -> void:
	# The near edge projects wider than the reference print. Make room
	# for that extra width before tilting the hovered sheet under its neighbor.
	var extra := 0.0
	if index >= 0 and index + 1 < hand.size():
		var slot: Transform3D = screen.table._rest_pose(hand[index].mesh)
		var face: PackedVector2Array = screen.table._face_quad(slot)
		var width := maxf(face[0].distance_to(face[1]),face[3].distance_to(face[2]))
		# The outer card's angled corner also needs a small gap to clear
		# the neighbor throughout its tilt. Keep zero spread fully disabled.
		extra = (maxf(0.0,width - hand[index].rect.size.x) + .01 * width) * smoothstep(0.0,0.35,float(Feel.values.spread))
	for i in hand.size():
		var entry: Dictionary = hand[i]
		if not _available(screen, entry.mesh): continue
		var delta := _offset(entry.rect.size, i, index)
		if i > index: delta.x += extra
		_slide(screen, entry, delta, 0.0, _delay(i, index))

static func _slide(screen, entry: Dictionary, offset: Vector2, duration := 0.0, delay := 0.0) -> void:
	var card: MeshInstance3D = entry.mesh
	var goal: Transform3D = screen.table._rest_pose(card)
	if not offset.is_zero_approx():
		var center: Vector2 = entry.rect.get_center()
		# Hover travels in the same plane as the fan. Retraction moves the
		# entire row below the screen while preserving each sheet's height.
		if duration > 0:
			goal.origin = screen.table._project(center + offset, goal.origin.y)
		else:
			var cam: Camera3D = screen.table.cam
			var plane := Plane(goal.basis.y.normalized(), goal.origin)
			goal.origin = plane.intersects_ray(cam.project_ray_origin(center + offset),cam.project_ray_normal(center + offset))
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
