extends Node3D

const Stock = preload("res://card_stock.gd")
const TileStock = preload("res://map/tile_stock.gd")
const Motion = preload("res://game_motion.gd")
const Layout = preload("res://map_lab/layout.gd")
const Contact = preload("res://map/card_shadow.gdshader")

# Stock is measured on screen, then projected at each card's resting depth.
var stock_footprint := Vector2.ZERO
var table: Node3D
var root := Node3D.new()
var shadow_plane := PlaneMesh.new()

# The tray can slide away below a picked card. Keep a second, clipped
# projection on its floor while the original projection falls on the map.
# Depth testing hides the part of the lower shadow underneath the brass.
class TrayProjection extends MeshInstance3D:
	var tray: MeshInstance3D
	var half_span: Vector2

	# Shared offers reparent from the sliding tray to the board on pickup.
	func _enter_tree() -> void:
		if not is_instance_valid(tray): return
		var extent := tray.mesh.get_aabb().size
		half_span = Vector2(extent.x, extent.z) * 0.5
		RenderingServer.frame_pre_draw.connect(_align)
		_align()

	func _align() -> void:
		if not is_instance_valid(tray) or not tray.is_inside_tree():
			queue_free()
			return
		var at := tray.global_position
		material_override.set_shader_parameter("tray_bounds", Vector4(at.x, at.z, half_span.x, half_span.y))

	func _exit_tree() -> void:
		if RenderingServer.frame_pre_draw.is_connected(_align):
			RenderingServer.frame_pre_draw.disconnect(_align)

func lift_shadow(card: MeshInstance3D, group: Node3D = null, tray_ink: ShaderMaterial = null) -> void:
	var shadow := card.get_node_or_null("ContactShadow") as MeshInstance3D
	if not shadow or shadow.has_meta("rest_state"): return
	# Avoid a second, hard-edged sun shadow crossing the softer projection.
	shadow.set_meta("rest_state", {"ink":shadow.material_override, "casting":card.cast_shadow})
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink: ShaderMaterial = shadow_plane.material.duplicate()
	ink.set_shader_parameter("airborne", true)
	shadow.material_override = ink
	if not is_instance_valid(group) or not tray_ink: return
	var tray := group.get_node_or_null("MerchantTray") as MeshInstance3D
	if not tray: return
	var upper := TrayProjection.new()
	upper.name = "TrayProjection"
	upper.mesh = shadow_plane
	upper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	upper.extra_cull_margin = 3.0
	upper.material_override = tray_ink.duplicate()
	upper.material_override.set_shader_parameter("airborne", true)
	upper.tray = tray
	shadow.add_child(upper)

func return_shadow(card: MeshInstance3D, motion: Tween) -> void:
	var shadow := card.get_node_or_null("ContactShadow") as MeshInstance3D
	if not shadow or not shadow.has_meta("rest_state"): return
	var finish := func():
		if not is_instance_valid(shadow) or not shadow.has_meta("rest_state"): return
		var rest: Dictionary = shadow.get_meta("rest_state")
		shadow.material_override = rest.ink
		card.cast_shadow = rest.casting
		shadow.remove_meta("rest_state")
		var upper := shadow.get_node_or_null("TrayProjection")
		if upper:
			shadow.remove_child(upper)
			upper.queue_free()
	if motion and motion.is_valid(): motion.finished.connect(finish, CONNECT_ONE_SHOT)
	else: finish.call()

func setup(bazaar: Node3D) -> void :
	table = bazaar
	table.add_child(self)
	add_child(root)
	var ink := ShaderMaterial.new()
	ink.shader = Contact
	ink.set_shader_parameter("paper_y", Layout.PAPER_Y)
	ink.set_shader_parameter("rest_y", Layout.CONTACT_Y)
	ink.set_shader_parameter("mat_thickness", Layout.MAT_THICKNESS)
	ink.set_shader_parameter("corner", Stock.Shape.CORNER_FRACTION)
	shadow_plane.size = Stock.FACE_SIZE
	shadow_plane.material = ink

func reset() -> void :
	stock_footprint = Vector2.ZERO
	table.end_map_drag()
	remove_child(root)
	root.queue_free()
	root = Node3D.new()
	add_child(root)

func place_battlefield(footprint: Rect2, art: String) -> MeshInstance3D:
	var height := Layout.CONTACT_Y + TileStock.FIELD_THICKNESS - TileStock.CARD_THICKNESS
	return place_card(footprint, art, height, Color.WHITE, Vector2.ZERO, null, true)

func place_card(footprint: Rect2, art: String, height: = 0.09, tint: = Color.WHITE, from_offset: = Vector2.ZERO, card_root: Node3D = null, field := false) -> MeshInstance3D:
	var card: MeshInstance3D = table._card(card_root if card_root else root, art, Vector3.ZERO)
	var pose := _card_pose(footprint, height)
	if field:
		# Anchor the base on the paper. Raising the print alone must never
		# shrink a two-card tile or slide it toward the camera.
		var center: Vector3 = table._project(footprint.get_center(), Layout.PAPER_Y)
		center.y = height
		pose = {"origin": center, "span": stock_size(center) * Vector2(2, 1)}
	card.position = pose.origin
	card.scale = Vector3(pose.span.x / Stock.FACE_SIZE.x, 1.0, pose.span.y / Stock.FACE_SIZE.y)
	if stock_footprint != Vector2.ZERO:
		TileStock.apply(card, field)
		# Inherit visibility and lifetime, including temporary cards during flights.
		var shadow := MeshInstance3D.new()
		shadow.name = "ContactShadow"
		shadow.mesh = shadow_plane
		if field:
			shadow.position.y = TileStock.CARD_THICKNESS - TileStock.FIELD_THICKNESS
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shadow.extra_cull_margin = 2.0
		card.add_child(shadow)
	if tint != Color.WHITE: tint_face(card, 0, tint)
	if from_offset != Vector2.ZERO:
		var destination := card.position
		card.position = table._project(footprint.get_center() + from_offset, height)
		Motion.tween(card).tween_property(card, "position", destination, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return card

func stock_size(center: Vector3) -> Vector2:
	var face := center + Vector3.UP * TileStock.FACE_Y
	var pixel: Vector2 = table.cam.unproject_position(face)
	return plane_rect(Layout.rect(pixel, stock_footprint), face.y).span

func _card_pose(rect: Rect2, height: float) -> Dictionary:
	if stock_footprint != Vector2.ZERO and rect.size.is_equal_approx(stock_footprint):
		var center: Vector3 = table._project(rect.get_center(), Layout.PAPER_Y)
		if is_equal_approx(height, Layout.CONTACT_Y + Layout.MAT_THICKNESS):
			# In perspective the middle of the projected print is slightly
			# nearer than the projection of the mesh origin.
			var half := Vector2.DOWN * stock_footprint.y * 0.5
			var north: Vector3 = table._project(rect.get_center() - half, height + TileStock.FACE_Y)
			var south: Vector3 = table._project(rect.get_center() + half, height + TileStock.FACE_Y)
			center = (north + south) * 0.5
		center.y = height
		return {"origin":center, "span":stock_size(center)}
	return plane_rect(rect, height)

func plane_rect(rect: Rect2, height: float) -> Dictionary:
	var origin: Vector3 = table._project(rect.get_center(), height)
	var west: Vector3 = table._project(Vector2(rect.position.x, rect.get_center().y), height)
	var east: Vector3 = table._project(Vector2(rect.end.x, rect.get_center().y), height)
	var north: Vector3 = table._project(Vector2(rect.get_center().x, rect.position.y), height)
	var south: Vector3 = table._project(Vector2(rect.get_center().x, rect.end.y), height)
	# Off-centre screen rays diverge sideways. Only their Z separation
	# contributes to a table-aligned plane's length.
	return {"origin": origin, "span": Vector2(absf(east.x-west.x), absf(south.z-north.z))}

func marker(rect: Rect2, tint: Color, height: = 0.055) -> void :
	var pose := plane_rect(rect, height)
	table._box(root, pose.origin, Vector3(pose.span.x, 0.02, pose.span.y), table._material("#" + tint.to_html(false)))

func outline(rect: Rect2, color: Color) -> void :
	for edge in [Rect2(rect.position, Vector2(rect.size.x, 3)),
		Rect2(Vector2(rect.position.x, rect.end.y - 3), Vector2(rect.size.x, 3)),
		Rect2(rect.position, Vector2(3, rect.size.y)),
		Rect2(Vector2(rect.end.x - 3, rect.position.y), Vector2(3, rect.size.y))]:
		marker(edge, color)

func card_slot(rect: Rect2, color: Color) -> void :
	marker(rect, color, 0.025)
	outline(rect, color.lightened(0.24))

func tint_face(card: MeshInstance3D, side: int, tint: Color) -> void :
	var ink: ShaderMaterial = card.get_surface_override_material(side).duplicate()
	ink.set_shader_parameter("print_tint", tint)
	card.set_surface_override_material(side, ink)

func fly_order(card: MeshInstance3D, destination: Rect2, height: float, flip: bool, tint: Color, yaw := 0.0) -> void :
	if flip:
		tint_face(card, 1, tint)
		if stock_footprint != Vector2.ZERO:
			height -= TileStock.CARD_THICKNESS - Stock.CARD_THICKNESS
	var travel: float = table.cam.unproject_position(card.global_position).distance_to(destination.get_center())
	var reach := clampf(travel / maxf(destination.size.y * 3.0, 1.0), 0.0, 1.0)
	var duration := lerpf(0.46, 0.61, reach) if flip else 0.50
	# A card released above the stack needs less extra lift than a card
	# flying from the hand. Protect the turning edge throughout the flip.
	var arc := maxf(0.38, card.scale.x * Stock.FACE_SIZE.x * 0.55 - maxf(0, card.position.y - height) * 0.55) if flip else 0.65
	var flight := Motion.tween(card)
	var pose := _card_pose(destination, height)
	var scale_to := Vector3(pose.span.x / Stock.FACE_SIZE.x, 1.0, pose.span.y / Stock.FACE_SIZE.y)
	var goal := Transform3D(Basis(Vector3.UP,yaw) * Basis.from_scale(scale_to), pose.origin)
	preload("res://map/card_flight.gd").play(flight,card,card.global_transform,goal,duration * table.tuning.flight_time,arc,flip)
	await flight.finished

func turn_card(card: MeshInstance3D, facing: Quaternion, lift: = 0.0) -> void :
	var before := card.quaternion
	var rest_height := card.position.y
	var turn := Motion.tween(card)
	turn.tween_method( func(t: float):
		card.quaternion = before.slerp(facing, t)
		card.position.y = rest_height + sin(t * PI * 0.5) * lift,
		0.0, 1.0, 0.26).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await turn.finished

func fly_card(motion: Tween, card: MeshInstance3D, destination: Rect2, height: float, seconds: float, arc: float, delay: = 0.0, rotation_to: = Vector3.ZERO, land := true) -> void :
	var pose := _card_pose(destination, height)
	var scale_to := Vector3(pose.span.x / Stock.FACE_SIZE.x, 1.0, pose.span.y / Stock.FACE_SIZE.y)
	table._fly(motion, card, pose.origin, seconds, arc, rotation_to, delay, true, scale_to, land)
