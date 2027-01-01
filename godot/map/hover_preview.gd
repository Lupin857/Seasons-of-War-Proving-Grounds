extends CanvasLayer

# Only explicitly registered controls can present a face. The board never
# receives a private texture, even for the duration of a peek.
const HandMotion = preload("res://map/hand_motion.gd")
var last_pointer := Vector2.INF
var source_pointer := Vector2.INF
var crossing_gap := false
var tuning := preload("res://map/mirage_tuning.gd").new()
var view := preload("res://map/mirage_preview.gd").new()
var screen
var current: Control
var candidate: Control
var resume_from := Vector2.INF
var tilted: MeshInstance3D
var tilt := Vector2.ZERO
var settling := {}
var aim := Vector2.ZERO
var elapsed := 0.0
var _revealing: MeshInstance3D
var _reveal_face := PackedVector2Array()

func setup(host: Control) -> void:
	screen = host
	layer = 2
	add_child(view.wind)
	add_child(view)
	view.setup(screen.table)
	add_child(tuning)
	tuning.setup()
	view.timings = tuning.timings
	RenderingServer.frame_pre_draw.connect(_draw_tilt)

func register(hit: Control, mesh: Node3D, ratio: float, art := "") -> void:
	hit.set_meta("mirage", {"mesh":mesh, "ratio":ratio, "art":art})

func _exit_tree() -> void:
	RenderingServer.frame_pre_draw.disconnect(_draw_tilt)
	_clear_tilt(true)

# Fan hit tests read the same lean as the renderer. Leave the base transform
# alone so drag handoff and the return animation retain their original poses.
func _draw_tilt() -> void:
	for card in settling:
		if is_instance_valid(card) and card.is_visible_in_tree():
			_render_lean(card, settling[card])
	if is_instance_valid(tilted) and tilted.is_visible_in_tree():
		_render_lean(tilted, tilt)

func visible_pose(card: MeshInstance3D) -> Transform3D:
	if card == tilted: return _lean_pose(card, tilt)
	if settling.has(card): return _lean_pose(card, settling[card])
	return card.global_transform

func _render_lean(card: MeshInstance3D, angle: Vector2) -> void:
	_draw_pose(card, _lean_pose(card, angle))

# The fan is dealt left to right. While the higher card still covers the
# right edge, tipping the lower one would push its corner through the print.
# Check both ends of the shared edge, including while a hover settles.
func _tilt_room(card: MeshInstance3D) -> float:
	var inspector := card.has_meta("inspector_slot")
	if inspector and not is_instance_valid(screen.board_fan): return 0.0
	var entries := HandMotion.row_entries(screen,card)
	var next: int = card.get_meta("inspector_slot" if inspector else "hand_slot") + 1
	if next >= entries.size(): return 1.0
	var higher: MeshInstance3D = entries[next].node if inspector else entries[next].mesh
	if not is_instance_valid(higher): return 1.0
	var a: PackedVector2Array = screen.table._face_quad(card.global_transform)
	var b: PackedVector2Array = screen.table._face_quad(higher.global_transform)
	var top := maxf(a[1].y,b[0].y)
	var bottom := minf(a[2].y,b[3].y)
	if top >= bottom: return 1.0
	var gap := INF
	for y in [top,bottom]:
		var right := a[1].lerp(a[2], inverse_lerp(a[1].y,a[2].y,y))
		var left := b[0].lerp(b[3], inverse_lerp(b[0].y,b[3].y,y))
		gap = minf(gap, left.x - right.x)
	return smoothstep(0.0, a[0].distance_to(a[1]) * 0.025, gap)

func _lean_pose(card: MeshInstance3D, angle: Vector2) -> Transform3D:
	# The hand lies on the table, while an open pile faces the camera.
	# Express the same motion in the plane of either fan.
	var frame := Basis.IDENTITY
	if card.has_meta("inspector_slot"):
		var camera: Basis = screen.table.cam.global_basis
		frame = Basis(camera.x, camera.z, -camera.y)
	elif card.has_meta("hand_slot"):
		frame = screen.board.hand_basis(0.0)
	var pose := card.global_transform
	var local := frame.inverse() * pose.basis
	var depth: float = screen.table._low_edge_depth(local)
	var fan := card.has_meta("hand_slot") or card.has_meta("inspector_slot")
	if fan: angle *= _tilt_room(card)
	local = Basis.from_euler(Vector3(-angle.y, 0.0, -angle.x)) * local
	pose.basis = frame * local
	var clearance := maxf(0, screen.table._low_edge_depth(local) - depth)
	if fan:
		# Maintain edge clearance along the sightline so the projected
		# center stays put while the print rotates around it.
		var ray: Vector3 = screen.table.cam.global_position - pose.origin
		pose.origin += ray * (clearance / maxf(0.001, frame.y.dot(ray)))
	else:
		pose.origin += frame.y * clearance
	return pose

func _draw_pose(card: MeshInstance3D, pose: Transform3D) -> void:
	RenderingServer.instance_set_transform(card.get_instance(), pose)
	# Render-only tilt bypasses the scene tree, so carry the rim with the print.
	for child_name in ["ContactShadow", "SelectionFX"]:
		var layer := card.get_node_or_null(child_name) as MeshInstance3D
		if layer:
			RenderingServer.instance_set_transform(layer.get_instance(), pose * layer.transform)

func _restore_pose(card: MeshInstance3D) -> void:
	if is_instance_valid(card) and card.is_inside_tree():
		_draw_pose(card, card.global_transform)

func _clear_tilt(immediate := false) -> void:
	if is_instance_valid(tilted) and tilted.is_inside_tree():
		settling[tilted] = tilt
	if immediate:
		for card in settling:
			if is_instance_valid(card): _restore_pose(card)
		settling.clear()
	aim = Vector2.ZERO
	tilted = null
	tilt = Vector2.ZERO

func _focus(card: MeshInstance3D) -> void:
	if tilted == card: return
	_clear_tilt()
	tilted = card
	if settling.has(card):
		tilt = settling[card]
		aim = tilt
		settling.erase(card)

func _settle(delta: float) -> void:
	for card in settling.keys():
		if not is_instance_valid(card):
			settling.erase(card)
			continue
		settling[card] *= exp(-delta * 32.0)
		if settling[card].length_squared() < 0.00000004:
			_restore_pose(card)
			settling.erase(card)

func _footprint(mesh: Node3D) -> Rect2:
	var quad: PackedVector2Array = screen.table._face_quad(mesh.global_transform)
	var area := Rect2(quad[0], Vector2.ZERO)
	for corner in quad: area = area.expand(corner)
	return area

func _beside(area: Rect2, bounds: Vector2, ratio: float) -> Rect2:
	return view.beside(area, bounds, ratio, tuning.timings.gap)

# Only the uppermost piece can lean safely. Decide once per hover using the
# printed footprint so neighboring cards never shift to make room.
func _may_tilt(mesh: MeshInstance3D) -> bool:
	if mesh.has_meta("tucked"): return false
	if not screen.on_map: return true
	for field in screen.field_cards.values():
		if field.mesh == mesh: return false
	var area := _footprint(mesh).grow(1.0)
	for other in screen.card_hits:
		if not is_instance_valid(other) or not other.is_visible_in_tree(): continue
		var card: MeshInstance3D = other.card
		if not is_instance_valid(card) or card == mesh or not card.is_visible_in_tree(): continue
		if card.global_position.y < mesh.global_position.y: continue
		if area.intersects(_footprint(card)): return false
	return true

func suspend_until_motion() -> void:
	reset()
	resume_from = screen.pointer

# Keep only an already approved, visible preview of this exact local order.
# The hit control is rebuilt during resolution and the turning card briefly
# goes edge-on. Use its stationary footprint until the pointer leaves.
func reveal_order(source: MeshInstance3D, exposed: MeshInstance3D) -> void:
	if not is_instance_valid(source) or not is_instance_valid(current) or not view.visible \
			or current.get_meta("mirage").mesh != source:
		suspend_until_motion()
		return
	_release_focus()
	_reveal_face = screen.table._face_quad(source.global_transform)
	_revealing = exposed
	source_pointer = screen.pointer

func _over_order() -> bool:
	return is_instance_valid(_revealing) and screen.active_order.card == _revealing \
		and not tuning.contains_pointer() and Geometry2D.is_point_in_polygon(screen.pointer,_reveal_face) \
		and not _over_standard()

# Cover only the mirage lookup. The original control continues to receive
# clicks and drops, and the wind still samples the entire pointer movement.
func _over_standard() -> bool:
	if not screen.on_map or not is_instance_valid(screen.board.root): return false
	for site in screen.tabletop.flags:
		var marker = screen.board.root.get_node_or_null("Standard%d" % site)
		if marker and marker.covers_pointer(screen.pointer): return true
	return false

func redraw() -> void:
	if not _over_order(): reset()

func begin_inspection() -> void:
	# The owner is still viewing the same pile. Let the approved print
	# dissipate while its physical cards spread, just as on pickup.
	pickup()
	resume_from = screen.pointer

func pickup() -> void:
	# Hand off the approved print to the normal erosion animation. Keep
	# sampling pointer wind so the lifted card stirs the departing grains.
	_record_exit()
	_release_focus()
	view.dismiss()

func reset() -> void:
	_release_focus()
	view.dismiss(true)
	view.wind.clear(screen.rules.state.get_instance_id() if screen.is_visible_in_tree() else -1)

func _release_focus() -> void:
	_revealing = null
	_reveal_face.clear()
	last_pointer = Vector2.INF
	source_pointer = Vector2.INF
	crossing_gap = false
	_clear_tilt(true)
	current = null
	candidate = null
	elapsed = 0.0

# Intersect the whole pointer step with the visible print. A fast mouse
# can cross a narrow order and land on another card in a single frame.
static func exit_direction(face: PackedVector2Array, start: Vector2, finish: Vector2) -> Vector2:
	# Diagonals meet at the projected print center even under perspective.
	var intersection = Geometry2D.segment_intersects_segment(face[0],face[2],face[1],face[3])
	if intersection == null: return (finish-start).normalized() # Edge-on during a flip.
	var center: Vector2 = intersection
	for i in 4:
		var a := face[i]
		var b := face[(i+1)%4]
		var normal := (b-a).orthogonal().normalized()
		if normal.dot(a-center) < 0.0: normal = -normal
		if (finish-start).dot(normal) <= 0.0: continue
		var hit = Geometry2D.segment_intersects_segment(start,finish,a,b)
		if hit != null: return (hit - center).normalized()
	# Occlusion or pickup can end hover before the physical edge is crossed.
	return (finish-center).normalized()

func _record_exit() -> void:
	if not is_instance_valid(current) or source_pointer == Vector2.INF: return
	var card = current.get_meta("mirage").mesh
	if is_instance_valid(card):
		view.exit_axis = exit_direction(screen.table._face_quad(visible_pose(card)),source_pointer,screen.pointer)

func _process(delta: float) -> void:
	view.wind.track(screen.pointer, delta, tuning.timings)
	if not settling.is_empty(): _settle(delta)
	if not screen.is_visible_in_tree():
		reset()
		return
	if _over_order():
		var area := Rect2(_reveal_face[0],Vector2.ZERO)
		for corner in _reveal_face: area = area.expand(corner)
		view.set_pointer(_follow_pointer(area,delta))
		source_pointer = screen.pointer
		return
	if not _reveal_face.is_empty():
		view.exit_axis = exit_direction(_reveal_face,source_pointer,screen.pointer)
		_release_focus()
		view.dismiss()
		if screen.resolving_motion:
			resume_from = screen.pointer
			return
	if is_instance_valid(screen.board_fan):
		if screen.board_fan.closing:
			suspend_until_motion()
			return
		if not screen.board_fan.ready_for_input:
			resume_from = screen.pointer
			return
	if screen.has_meta("returning_hand"):
		suspend_until_motion()
		return
	if resume_from != Vector2.INF:
		if screen.pointer.distance_squared_to(resume_from) < 4.0: return
		resume_from = Vector2.INF
	var viewport := get_viewport()
	# Pickup already dismissed the preview. Keep sampling wind while dragging.
	if is_instance_valid(screen.drag_mesh): return
	if screen.placing_order or screen.resolving_motion or viewport.gui_is_dragging():
		reset()
		return
	var hit := viewport.gui_get_hovered_control()
	# Godot caches the Control under a still mouse. Its 3D face can slide
	# away without another input event, even after the user nudges the mouse.
	if hit is Button and hit.has_meta("mirage") and hit in screen.card_hits:
		var mesh: MeshInstance3D = hit.get_meta("mirage").mesh
		if not is_instance_valid(mesh) or mesh.has_meta("returning_to_slot") or screen._front_card(screen.pointer) != hit:
			hit = null
		elif not mesh.has_meta("hand_slot") and not mesh.has_meta("inspector_slot") and not mesh.has_meta("tray_slot") and _over_standard():
			hit = null
	if hit != current: _record_exit()
	var over_fan: bool = hit != null and hit.has_meta("fan_card") and screen.is_ancestor_of(hit)
	# Only pointer travel can hand off focus. The fan's own tweens can
	# move a face under a stationary cursor and generate GUI enter signals.
	if last_pointer != screen.pointer:
		last_pointer = screen.pointer
		# A lifted fighter carries its tucked titles. Keep the row still
		# while reading one of them so the target stays under the pointer.
		var tucked: bool = hit is Button and hit in screen.card_hits and is_instance_valid(hit.card) and hit.card.has_meta("tucked")
		crossing_gap = not over_fan and not tucked and HandMotion.in_gap(screen, screen.pointer)
		if over_fan:
			HandMotion.focus_card(screen, hit.get_meta("fan_card"))
		elif not crossing_gap and not tucked:
			HandMotion.release_focus(screen)
	if crossing_gap: return
	if over_fan:
		var card: MeshInstance3D = hit.get_meta("fan_card")
		if is_instance_valid(current): view.dismiss()
		current = null
		candidate = null
		if not is_instance_valid(card):
			_clear_tilt()
			return
		if (card.has_meta("table_motion") and not HandMotion.spring_active(card)) or not screen.has_meta("spread_card") or screen.get_meta("spread_card") != card:
			_clear_tilt()
			return
		_focus(card)
		_follow_pointer(_footprint(card), delta)
		return
	if not hit or not hit.has_meta("mirage") or not hit.is_visible_in_tree() or not screen.is_ancestor_of(hit):
		_clear_tilt()
		if is_instance_valid(current): view.dismiss()
		current = null
		candidate = null
		return
	var data: Dictionary = hit.get_meta("mirage")
	if not is_instance_valid(data.mesh) or not data.mesh.is_visible_in_tree():
		reset()
		return
	if candidate != hit:
		_focus(data.mesh if _may_tilt(data.mesh) else null)
		candidate = hit
		elapsed = 0.0
	else:
		elapsed += delta * 1000.0
	var area := _footprint(data.mesh)
	if not area.has_area():
		reset()
		return
	var pointer := _follow_pointer(area, delta)
	source_pointer = screen.pointer
	var bounds := viewport.get_visible_rect().size
	var rect := _beside(area, bounds, data.ratio)
	if current != hit:
		var switching := view.visible
		if not switching and elapsed < tuning.timings.hover: return
		current = hit
		view.present(data.mesh, rect, switching, data.art)
	view.place(tuning.avoid_panel(rect))
	view.set_pointer(pointer)

func _follow_pointer(area: Rect2, delta: float) -> Vector2:
	if not area.has_area(): return Vector2.ZERO
	var pointer: Vector2 = ((screen.pointer - area.get_center()) * 2.0 / area.size).clamp(-Vector2.ONE, Vector2.ONE)
	if is_instance_valid(tilted):
		# Two stages soften acceleration and deceleration without overshoot.
		var weight := 1.0 - exp(-delta * 34.0)
		var target := pointer * deg_to_rad(tuning.timings.table_tilt)
		if tilted.has_meta("hand_slot"):
			target = view.preview_angle(pointer)
		elif tilted.has_meta("inspector_slot"):
			# A front-facing print needs more tilt to show the same depth.
			target = pointer * deg_to_rad(tuning.timings.inspector_tilt)
		aim = aim.lerp(target, weight)
		tilt = tilt.lerp(aim, weight)
	return pointer
