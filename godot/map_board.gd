extends Node3D

signal card_airflow(start: Vector2, finish: Vector2, speed: Vector2, half_width: float)

const Stock = preload("res://card_stock.gd")
const TileStock = preload("res://map/tile_stock.gd")
const Feel = preload("res://map/feel.gd")
const Motion = preload("res://game_motion.gd")
const Layout = preload("res://map_lab/layout.gd")
const Contact = preload("res://map/card_shadow.gdshader")

# Screen footprint is a layout hint. It never determines physical card size.
var stock_footprint := Vector2.ZERO
var hand_facing := 0.0
var table: Node3D
var root := Node3D.new()
var shadow_plane := PlaneMesh.new()
var stack_shadow: ShaderMaterial
var unit_shadow: ShaderMaterial
var _air_positions := {}

func standard_clearance() -> float:
	var top := 0.
	for site in 3:
		var marker = root.get_node_or_null("Standard%d" % site)
		if marker and marker.is_visible_in_tree(): top = maxf(top,marker.clearance_y())
	return top

func stir_standards(delta: float) -> void:
	var flags := []
	for site in 3:
		var marker = root.get_node_or_null("Standard%d" % site)
		if marker: flags.append(marker)
	var share_wind := card_airflow.has_connections()
	if (flags.is_empty() and not share_wind) or Motion.skip_visuals():
		_air_positions.clear()
		return
	var now := {}
	var cam: Camera3D = table.cam
	for card: MeshInstance3D in get_tree().get_nodes_in_group(&"map_wind_cards"):
		if not card.is_visible_in_tree() or card.get_viewport() != get_viewport(): continue
		var pos := card.global_position
		var id := card.get_instance_id()
		now[id] = pos
		var old: Vector3 = _air_positions.get(id,pos)
		if old.distance_squared_to(pos) < .000001: continue
		# Project both endpoints through today's camera so camera motion
		# alone never appears to be a card sweeping over the board.
		var start := cam.unproject_position(old)
		var finish := cam.unproject_position(pos)
		var speed := (finish-start)/maxf(delta,.001)
		if speed.length_squared() < 900.: continue
		var width := finish.distance_to(cam.unproject_position(pos+card.global_basis.x*Stock.FACE_SIZE.x*.5))
		for marker in flags: marker.card_pass(start,finish,speed,width)
		if share_wind: card_airflow.emit(start,finish,speed,width)
	_air_positions = now

func setup(bazaar: Node3D) -> void :
	table = bazaar
	table.add_child(self)
	add_child(root)
	var ink := ShaderMaterial.new()
	ink.shader = Contact
	ink.set_shader_parameter("paper_y", Layout.PAPER_Y)
	ink.set_shader_parameter("rest_y", Layout.CONTACT_Y)
	ink.set_shader_parameter("back_offset", TileStock.BACK_OFFSET)
	ink.set_shader_parameter("mat_thickness", Layout.MAT_THICKNESS)
	ink.set_shader_parameter("corner", Stock.Shape.CORNER_FRACTION)
	shadow_plane.size = Stock.FACE_SIZE
	shadow_plane.material = ink

func reset() -> void :
	stack_shadow = null
	unit_shadow = null
	stock_footprint = Vector2.ZERO
	table.end_map_drag()
	remove_child(root)
	root.queue_free()
	root = Node3D.new()
	add_child(root)

func cast_on_stack(card: MeshInstance3D, unit := false) -> void:
	# Order cards share one projection material and the normal shadow mesh.
	if not stack_shadow:
		stack_shadow = shadow_plane.material.duplicate()
		stack_shadow.set_shader_parameter("stacked", true)
	if unit and not unit_shadow:
		unit_shadow = stack_shadow.duplicate()
		unit_shadow.set_shader_parameter("unit_fan",true)
	card.get_node("ContactShadow").material_override = unit_shadow if unit else stack_shadow

func place_battlefield(footprint: Rect2, art: String) -> MeshInstance3D:
	var height := Layout.CONTACT_Y + TileStock.FIELD_THICKNESS - TileStock.CARD_THICKNESS
	return place_card(footprint, art, height, Color.WHITE, Vector2.ZERO, null, true)

func place_card(footprint: Rect2, art: String, height: = 0.09, tint: = Color.WHITE, from_offset: = Vector2.ZERO, card_root: Node3D = null, field := false, enlarged := false) -> MeshInstance3D:
	var card: MeshInstance3D = table._card(card_root if card_root else root, art, Vector3.ZERO)
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	var pose := _card_pose(footprint, height, enlarged)
	if field:
		# Anchor the base on the paper. Raising the print alone must never
		# shrink a two-card tile or slide it toward the camera.
		var center: Vector3 = table._project(footprint.get_center(), Layout.PAPER_Y)
		center.y = height
		pose = {"origin": center, "span": Layout.WORLD_CARD * Vector2(2, 1)}
	card.position = pose.origin
	card.scale = Vector3(pose.span.x / Stock.FACE_SIZE.x, 1.0, pose.span.y / Stock.FACE_SIZE.y)
	if stock_footprint != Vector2.ZERO:
		TileStock.apply(card, field)
		card.add_to_group(&"map_wind_cards")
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

# One inclined plane for the fan. Rotate the fan first in its own plane,
# then lean the entire row toward the lens. Raising the pivot keeps its
# bottom corners out of the table without moving the printed screen anchors.
func hand_basis(yaw: float) -> Basis:
	var pitch := Vector3.UP.angle_to(table.cam.global_basis.z) * hand_facing
	return Basis(Vector3.RIGHT,pitch) * Basis(Vector3.UP,yaw)

func hand_pose(flat: Transform3D, yaw: float, anchor_y := INF, layer := 0.) -> Transform3D:
	var cam: Camera3D = table.cam
	var basis := hand_basis(yaw)
	var size := flat.basis.get_scale()
	var pixel := cam.unproject_position(flat.origin)
	var pivot: Vector3 = table._project(Vector2(pixel.x, pixel.y if is_inf(anchor_y) else anchor_y),flat.origin.y-layer)
	var rise := Stock.FACE_SIZE.y * size.z * 0.70 * absf(basis.y.z)
	# Scale the distance to the reference fan about the lens. Every point
	# keeps its projected position, while actual stock stays the same size.
	var physical := stock_scale()
	var ratio := physical.x / size.x
	var centre := cam.global_position.lerp(pivot + Vector3.UP * rise,ratio)
	var plane := Plane(basis.y, centre + basis.y*layer)
	var point: Vector3 = plane.intersects_ray(cam.project_ray_origin(pixel),cam.project_ray_normal(pixel))
	return Transform3D(basis * Basis.from_scale(physical),point)

func stock_scale() -> Vector3:
	return Vector3(Layout.WORLD_CARD.x / Stock.FACE_SIZE.x, 1.0, Layout.WORLD_CARD.y / Stock.FACE_SIZE.y)

# All enlarged copies in a row use the same reference depth. Never stretch
# a print independently on X and Z to compensate for the angle of the lens.
func enlarged_span(rect: Rect2) -> Vector2:
	var center := get_viewport().get_visible_rect().size * 0.5
	var width: float = plane_rect(Layout.rect(center,rect.size),Layout.PAPER_Y).span.x
	return Layout.WORLD_CARD * (width / Layout.WORLD_CARD.x)

func _card_pose(rect: Rect2, height: float, enlarged := false) -> Dictionary:
	if stock_footprint == Vector2.ZERO: return plane_rect(rect, height)
	if enlarged:
		return {"origin":table._project(rect.get_center(),height), "span":enlarged_span(rect)}
	# Stacks grow vertically from the paper. An elevated source such as a
	# hand or tray instead specifies its own screen anchor at that height.
	var center: Vector3 = table._project(rect.get_center(),Layout.PAPER_Y if rect.size.is_equal_approx(stock_footprint) else height)
	center.y = height
	return {"origin":center, "span":Layout.WORLD_CARD}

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

func fly_order(card: MeshInstance3D, destination: Rect2, height: float, flip: bool, yaw := 0.0) -> void :
	if flip and stock_footprint != Vector2.ZERO:
		TileStock.flatten(card)
		height -= TileStock.CARD_THICKNESS - Stock.CARD_THICKNESS
	var travel: float = table.cam.unproject_position(card.global_position).distance_to(destination.get_center())
	var reach := clampf(travel / maxf(destination.size.y * 3.0, 1.0), 0.0, 1.0)
	var duration: float = (lerpf(0.46,0.61,reach) if flip else 0.50) * table.tuning.flight_time
	var flip_start := 0.0
	var flip_duration := 0.0
	if stock_footprint != Vector2.ZERO:
		duration = (Feel.values.order_flight_ms + reach*Feel.values.order_distance_ms)*0.001
		if flip:
			flip_start = Feel.values.order_flip_delay_ms*0.001
			flip_duration = Feel.values.order_flip_ms*0.001
	# A card released above the stack needs less extra lift than a card
	# flying from the hand. Protect the turning edge throughout the flip.
	var arc := maxf(0.38, card.scale.x * Stock.FACE_SIZE.x * 0.55 - maxf(0, card.position.y - height) * 0.55) if flip else 0.65
	var flight := Motion.tween(card)
	var pose := _card_pose(destination, height)
	var scale_to := Vector3(pose.span.x / Stock.FACE_SIZE.x, 1.0, pose.span.y / Stock.FACE_SIZE.y)
	var goal := Transform3D(Basis(Vector3.UP,yaw) * Basis.from_scale(scale_to), pose.origin)
	preload("res://map/card_flight.gd").play(flight,card,card.global_transform,goal,duration,arc,flip,false,0.0,flip_start,flip_duration)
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
