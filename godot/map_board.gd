extends Node3D

const Stock = preload("res://card_stock.gd")
const Motion = preload("res://game_motion.gd")

# The Map layout uses pixels for input. Only the center is projected back
# to the table. Every stock card has a single size in world coordinates.
var stock_span := Vector2.ZERO
var stock_footprint := Vector2.ZERO
var table: Node3D
var root := Node3D.new()

func setup(bazaar: Node3D) -> void :
	table = bazaar
	table.add_child(self)
	add_child(root)

func reset() -> void :
	stock_span = Vector2.ZERO
	table.end_map_drag()
	remove_child(root)
	root.queue_free()
	root = Node3D.new()
	add_child(root)

func place_card(footprint: Rect2, art: String, height: = 0.09, tint: = Color.WHITE, from_offset: = Vector2.ZERO, card_root: Node3D = null) -> MeshInstance3D:
	var card: MeshInstance3D = table._card(card_root if card_root else root, art, Vector3.ZERO)
	var pose := _card_pose(footprint, height)
	card.position = pose.origin
	card.scale = Vector3(pose.span.x / Stock.FACE_SIZE.x, 1.0, pose.span.y / Stock.FACE_SIZE.y)
	if tint != Color.WHITE: tint_face(card, 0, tint)
	if from_offset != Vector2.ZERO:
		var destination := card.position
		card.position = table._project(footprint.get_center() + from_offset, height)
		Motion.tween(card).tween_property(card, "position", destination, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return card

func _card_pose(rect: Rect2, height: float) -> Dictionary:
	if stock_span != Vector2.ZERO and rect.size.is_equal_approx(stock_footprint):
		var center: Vector3 = table._project(rect.get_center(), preload("res://map_lab/layout.gd").PAPER_Y)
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

func fly_order(card: MeshInstance3D, destination: Rect2, height: float, flip: bool, tint: Color) -> void :
	if flip:
		tint_face(card, 1, tint)
	var clearance := card.scale.x * Stock.FACE_SIZE.x * 0.55 if flip else 0.0
	var flight := Motion.tween(card)
	fly_card(flight, card, destination, height, 0.46 if flip else 0.39, maxf(0.65, clearance),
		0.0, Vector3(0, 0, PI) if flip else Vector3.ZERO)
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
