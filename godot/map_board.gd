extends Node3D

const Stock = preload("res://card_stock.gd")
const TileStock = preload("res://map/tile_stock.gd")
const Motion = preload("res://game_motion.gd")
const Layout = preload("res://map_lab/layout.gd")
const Contact = preload("res://map/card_shadow.gdshader")

# The Map layout uses pixels for input. Only the center is projected back
# to the table. Every stock card has a single size in world coordinates.
var stock_span := Vector2.ZERO
var stock_footprint := Vector2.ZERO
var table: Node3D
var root := Node3D.new()
var shadow_plane := PlaneMesh.new()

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
	stock_span = Vector2.ZERO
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
		pose = {"origin": center, "span": stock_span * Vector2(2, 1)}
	card.position = pose.origin
	card.scale = Vector3(pose.span.x / Stock.FACE_SIZE.x, 1.0, pose.span.y / Stock.FACE_SIZE.y)
	if stock_span != Vector2.ZERO:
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

func _card_pose(rect: Rect2, height: float) -> Dictionary:
	if stock_span != Vector2.ZERO and rect.size.is_equal_approx(stock_footprint):
		var center: Vector3 = table._project(rect.get_center(), Layout.PAPER_Y)
		center.y = height
		return {"origin":center, "span":stock_span}
	return plane_rect(rect, height)

func plane_rect(rect: Rect2, height: float) -> Dictionary:
	var origin: Vector3 = table._project(rect.get_center(), height)
	var west: Vector3 = table._project(Vector2(rect.position.x, rect.get_center().y), height)
	var east: Vector3 = table._project(Vector2(rect.end.x, rect.get_center().y), height)
	var north: Vector3 = table._project(Vector2(rect.get_center().x, rect.position.y), height)
	var south: Vector3 = table._project(Vector2(rect.get_center().x, rect.end.y), height)
	return {"origin": origin, "span": Vector2(west.distance_to(east), north.distance_to(south))}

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
		if stock_span != Vector2.ZERO:
			height -= TileStock.CARD_THICKNESS - Stock.CARD_THICKNESS
	var travel: float = table.cam.unproject_position(card.global_position).distance_to(destination.get_center())
	var reach := clampf(travel / maxf(destination.size.y * 3.0, 1.0), 0.0, 1.0)
	var duration := lerpf(0.30, 0.46, reach) if flip else 0.39
	# A card released above the stack needs less extra lift than a card
	# flying from the hand. Protect the turning edge throughout the flip.
	var arc := maxf(0.38, card.scale.x * Stock.FACE_SIZE.x * 0.55 - maxf(0, card.position.y - height) * 0.55) if flip else 0.65
	var flight := Motion.tween(card)
	var start_y := card.position.y
	fly_card(flight, card, destination, height, duration, arc,
		0.0, Vector3(0, yaw, PI if flip else 0.0))
	if flip and stock_span != Vector2.ZERO:
		flight.parallel().tween_method(func(t: float):
			var base := lerpf(minf(start_y, height), height, smoothstep(0.0, 0.4, t))
			card.position.y = maxf(card.position.y, base + table._low_edge_depth(card.basis)),
			0.0, 1.0, duration * table.tuning.flight_time)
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
