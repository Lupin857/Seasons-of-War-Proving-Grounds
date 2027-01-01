extends Node3D

const GameMotion = preload("res://game_motion.gd")



signal closed

const SIZE = preload("res://card_shape.gd").SIZE
const SPACING: = 0.79
const TURN: = 6.0
const DROP: = 0.03
const PILE_LIFT: = 0.62
const SHADOW_REACH: = 0.19
const SHADOW_PLANES: = [&"fan_shadow_0", &"fan_shadow_1", &"fan_shadow_2"]
var cards: Array = []
var slots: Array[Vector3] = []
var rotations: Array[Basis] = []
var homes: Array[Transform3D] = []
var stack_order: Array[Dictionary] = []
var source_sheets: Array[Node3D] = []
var original_order: Array = []
var poses: = []
var table: Node3D
var cam: Camera3D
var backdrop: = MeshInstance3D.new()
var shade: = StandardMaterial3D.new()
var captions: = CanvasLayer.new()
var title: = Label.new()
var empty: = Label.new()
var target_labels: Array[PanelContainer] = []
var scroll_offset: = 0.0
var scroll_max: = 0.0
var camera_depth: = 0.0
var card_pixels: = 0.0
var map_inspection := false
var print_size := SIZE
const MAP_DIM := 0.17
var retracted := false
var shade_motion: Tween
var ready_for_input: = false
var closing: = false
var dock: = Rect2()
var dock_projection_depth: = 0.0
var active_motion: Tween
var shifts: = {}
var shadow_poses: Array[Transform3D] = []
var shadow_visibility: Array[bool] = []

func build(owner_table: Node3D, names: Array, ordered_names: Array, group: Node3D, fallback: Vector3, heading: String, empty_message: String, placement: = Rect2(), physical_sources: Array[Node3D] = []) -> void :
	table = owner_table
	cam = table.cam
	dock = placement
	if map_inspection: print_size = preload("res://map_lab/layout.gd").WORLD_CARD


	var rect: = get_viewport().get_visible_rect()
	var stock_pixel_width: = cam.unproject_position(fallback + Vector3.RIGHT * print_size.x).distance_to(cam.unproject_position(fallback))
	card_pixels = minf(rect.size.x / 3.75, clampf(stock_pixel_width * 1.13, 128, 168)) * 1.35
	if dock.has_area():
		var width: = maxf(1, float(names.size() - 1) * SPACING + 1.15)
		card_pixels = minf(dock.size.x / width, dock.size.y / (print_size.y / print_size.x + 0.18))
	camera_depth = rect.size.y * print_size.x / (2 * tan(deg_to_rad(cam.fov) * 0.5) * card_pixels)
	dock_projection_depth = camera_depth
	camera_depth = minf(camera_depth, cam.position.distance_to(fallback) * 0.78)
	if not dock.has_area(): card_pixels = rect.size.y * print_size.x / (2 * tan(deg_to_rad(cam.fov) * 0.5) * camera_depth)
	if not physical_sources.is_empty():
		source_sheets.assign(physical_sources)
	elif is_instance_valid(group):
		if group is MeshInstance3D and group.mesh == table.card_mesh: source_sheets.append(group)
		for sheet in group.find_children("*", "MeshInstance3D", true, false):
			if sheet.mesh == table.card_mesh: source_sheets.append(sheet)
	if physical_sources.is_empty():
		source_sheets.sort_custom( func(a, b): return a.global_position.y < b.global_position.y)
	var visible_layers: = mini(names.size(), source_sheets.size())
	var first_visible: = names.size() - visible_layers
	for i in names.size():
		var stack: = Transform3D(Basis.IDENTITY, fallback)
		if visible_layers > 0:
			stack = source_sheets[maxi(0, source_sheets.size() - names.size() + i)].global_transform
		var node: MeshInstance3D = table._card(self, names[i], stack.origin, true)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if map_inspection else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.set_instance_shader_parameter(&"fan_shadow_strength", Vector3.ZERO)
		if map_inspection:
			preload("res://map/tile_stock.gd").apply(node, false)
			for side in [0, 1]:
				var ink: ShaderMaterial = node.get_surface_override_material(side).duplicate()
				ink.shader = preload("res://map/inspector_print.gdshader")
				ink.set_shader_parameter("linen", preload("res://linen_stock.gd").normal_map())
				preload("res://card_stock.gd").bind_print(ink,node.get_surface_override_material(side).get_shader_parameter("print_art"))
				node.set_surface_override_material(side, ink)
			if not physical_sources.is_empty(): node.set_meta("turn_from_back", true)
		node.global_transform = stack
		if node.has_meta("turn_from_back"): node.rotate_object_local(Vector3.BACK, PI)
		var visible_in_stack: = i >= first_visible or (visible_layers == 0 and i == names.size() - 1)
		node.visible = visible_in_stack
		stack_order.append({"node": node, "name": names[i], "home": stack, "visible_in_stack": visible_in_stack, "rank": i})


	var pool: = stack_order.duplicate()
	for name_in_fan in ordered_names:
		var index: = pool.find_custom( func(card): return card.name == name_in_fan)
		if index >= 0: cards.append(pool.pop_at(index))
	cards.append_array(pool)
	for card in cards: homes.append(card.home)
	for sheet in source_sheets: sheet.hide()
	table.contacts.set_pile_vacated(source_sheets, true)
	original_order = cards.duplicate()
	_make_backdrop()
	_make_caption(heading, empty_message if cards.is_empty() else "")
	if dock.has_area(): captions.hide()
	_layout()
	var gap: = _opening_gap()
	var spread: = gap * maxi(0, cards.size() - 1)
	var duration: = 0.553 - minf(0.2, spread)
	active_motion = GameMotion.tween(self).set_parallel(true)
	active_motion.tween_property(shade, "albedo_color:a", 0.0 if dock.has_area() else (MAP_DIM if map_inspection else 0.68), 0.22)
	for i in cards.size():
		var card: Dictionary = cards[i]
		var delay := GameMotion.deal_delay(cards.size() - 1 - int(card.rank), cards.size(), spread)
		if not card.visible_in_stack: active_motion.tween_callback(card.node.show).set_delay(delay)
		_pile_glide(active_motion, card.node, card.home, Transform3D(rotations[i], slots[i]), duration, delay, true)
	active_motion.tween_callback( func(): ready_for_input = true).set_delay(duration + spread)

func _opening_gap() -> float:
	return clampf(.32/maxi(1,cards.size()-1),.024,.05)

func _make_backdrop() -> void:
	var rect := get_viewport().get_visible_rect()
	var depth := camera_depth + .88
	var quad := QuadMesh.new()
	var height := 2*tan(deg_to_rad(cam.fov)*.5)*depth
	quad.size = Vector2(height*rect.size.aspect(),height)*1.12
	backdrop.mesh = quad
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.albedo_color = Color(.047,.031,.020,0)
	backdrop.material_override = shade
	backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(backdrop)
	backdrop.global_transform = Transform3D(cam.global_basis,cam.project_position(rect.get_center(),depth))

func _make_caption(heading: String, message: String) -> void:
	add_child(captions)
	captions.layer = 0
	for label in [title,empty]:
		captions.add_child(label)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.modulate = Color("#f3e4ca")
		label.add_theme_font_size_override("font_size",20 if label==title else 16)
	title.text = heading
	empty.text = message

func hide_targets() -> void:
	for panel in target_labels:
		panel.hide()
		panel.queue_free()
	target_labels.clear()

func show_targets(picks: Array, seat: int, role: String) -> void:
	hide_targets()
	for pick in picks:
		var transfer: bool = pick.seat==seat and ((role=="attack" and pick.pile=="defense") or (role=="defense" and pick.pile=="attack"))
		if pick.pile!="discard" and not transfer: continue
		var rect := Rect2()
		for i in 4:
			var offset: Vector2 = [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)][i]*pick.size
			var p := cam.unproject_position(pick.pos+Vector3(offset.x,.04,offset.y))
			rect = Rect2(p,Vector2.ZERO) if i==0 else rect.expand(p)
		var panel := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color(.16,.12,.08,.88)
		style.set_corner_radius_all(8)
		style.set_border_width_all(1)
		style.border_color = Color("#e4c58c")
		panel.add_theme_stylebox_override("panel",style)
		captions.add_child(panel)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.position = rect.position
		panel.size = rect.size
		var label := Label.new()
		label.text = "Discard" if pick.pile=="discard" else ("Offense" if pick.pile=="attack" else "Defense")
		label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		panel.add_child(label)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		target_labels.append(panel)

static func fan_row(count: int, card_pixels: float, spacing: = SPACING, turn: = TURN, drop: = DROP, aspect: = SIZE.x / SIZE.y) -> Dictionary:
	var centers: = []
	var angles: = []
	var bounds: = Rect2()
	var h: = card_pixels / aspect
	for i in count:
		var d: = i - (count - 1) * 0.5
		var center: = Vector2(d * spacing * card_pixels, drop * d * d * card_pixels)
		var angle: = deg_to_rad(d * turn)
		var half: = Vector2(absf(cos(angle)) * card_pixels + absf(sin(angle)) * h, absf(sin(angle)) * card_pixels + absf(cos(angle)) * h) * 0.5
		var bounds_i: = Rect2(center - half, half * 2)
		bounds = bounds_i if i == 0 else bounds.merge(bounds_i)
		centers.append(center)
		angles.append(angle)
	return {"centers": centers, "angles": angles, "bounds": bounds}

func _layout() -> void :
	var screen: = get_viewport().get_visible_rect()
	var columns: = mini(8, maxi(1, cards.size()))
	var area: = dock if dock.has_area() else screen
	while columns > 1 and fan_row(columns, card_pixels, SPACING, TURN, DROP, print_size.aspect()).bounds.size.x > area.size.x - (8 if dock.has_area() else 76):
		columns -= 1
	var rows: = []
	var total: = 0.0
	var width: = 0.0
	for start in range(0, cards.size(), columns):
		var row: = fan_row(mini(columns, cards.size() - start), card_pixels, SPACING, TURN, DROP, print_size.aspect())
		rows.append(row)
		total += row.bounds.size.y + 18
		width = maxf(width, row.bounds.size.x)
	total = maxf(0, total - 18)
	var room: = area.size.y if dock.has_area() else maxf(100, screen.size.y - 170)
	scroll_max = maxf(0, total - room)
	scroll_offset = clampf(scroll_offset, 0, scroll_max)
	var y: = area.position.y + (area.size.y - minf(total, room)) * 0.5 + (0 if dock.has_area() else 12)
	var title_x: = maxf(16, (screen.size.x - maxf(240, width)) * 0.5)
	title.position = Vector2(title_x, y - 42)
	empty.position = Vector2(title_x, y)
	y -= scroll_offset
	slots.clear()
	rotations.clear()
	poses.clear()
	var face_up: = Basis(cam.global_basis.x, cam.global_basis.z, - cam.global_basis.y)
	for row in rows:
		var bounds: Rect2 = row.bounds
		for j in row.centers.size():
			var point: Vector2 = row.centers[j]
			point += Vector2(area.get_center().x - bounds.get_center().x, y - bounds.position.y)
			var angle: float = row.angles[j]
			var depth: float = (minf(camera_depth, cam.far - 5.0) if dock.has_area() else camera_depth) - int(cards[slots.size()].rank) * 0.038
			poses.append({"center": point, "angle": angle, "size": Vector2(card_pixels, card_pixels / print_size.aspect()) * (1.0 if dock.has_area() else camera_depth / depth)})
			slots.append(cam.project_position(point, depth))
			var scale_factor: = depth / dock_projection_depth if dock.has_area() else 1.0
			rotations.append((face_up * Basis(Vector3.UP, - angle)).scaled_local(Vector3(print_size.x / SIZE.x, 1.0, print_size.y / SIZE.y) * scale_factor))
		y += bounds.size.y + 18
	_assign(false)

func _assign(animate: bool, except: Node3D = null) -> void :
	for i in cards.size():
		var node: Node3D = cards[i].node
		node.set_meta("home", slots[i])
		node.set_meta("rest_rot", rotations[i].get_euler())
		node.set_meta("slot_pose", Transform3D(rotations[i], slots[i]))
		if not animate or node == except: continue
		stop_shift(node)
		table._stop_card_motion(node)
		var move: = GameMotion.tween(self).bind_node(node)
		shifts[node] = move
		_glide(move, node, Transform3D(rotations[i], slots[i]), 0.27, 0)

func stop_shift(node: Node3D) -> void:
	var motion: Tween = shifts.get(node)
	if motion and motion.is_valid(): motion.kill()
	shifts.erase(node)

func _glide(tween: Tween, node: Node3D, target: Transform3D, duration: float, delay: float) -> void:
	var start := node.global_transform
	tween.tween_method(func(t:float): node.global_transform=start.interpolate_with(target,smoothstep(0,1,t)),0.0,1.0,duration).set_delay(delay)

# The first beat is a straight lift with the print level. The card gains
# clearance before the face tilts or travels sideways toward its fan slot.
func _pile_glide(tween: Tween, node: Node3D, stack: Transform3D, fan_pose: Transform3D,
		duration: float, delay: float, opening: bool) -> void :
	var progress: float = node.get_meta("open_progress", 1.0) if not opening else 1.0
	tween.tween_method( func(time: float):
		var t: = time if opening else (1.0 - time) * progress
		if opening and node.has_meta("turn_from_back"): node.set_meta("open_progress", time)
		var move := smoothstep(0.04, 1.0, t)
		var lift := 16.0 * t * t * (1.0 - t) * (1.0 - t)
		var pose := stack.interpolate_with(fan_pose, move)
		pose.origin.y += PILE_LIFT * lift
		if node.has_meta("turn_from_back"):
			# Start with the same face-down silhouette as the source. Lift
			# toward the camera before turning, then settle into the fan.
			var turn := smoothstep(0.15, 0.83, t)
			var basis := pose.basis.orthonormalized()
			pose.basis = (basis * Basis(Vector3.BACK, PI * (1.0 - turn))).scaled_local(pose.basis.get_scale())
		node.global_transform = pose
		, 0.0, 1.0, duration).set_delay(delay)

func slot_at(screen: Vector2) -> int:
	var front := -1
	for i in poses.size():
		var point: Vector2 = (screen-poses[i].center).rotated(-poses[i].angle)
		if Rect2(-poses[i].size*.5,poses[i].size).has_point(point):
			if front<0 or int(cards[i].rank)>int(cards[front].rank): front=i
	return front

func rearrange(node: Node3D, screen: Vector2) -> void:
	var next := slot_at(screen)
	var old := cards.find_custom(func(entry): return entry.node==node)
	if next<0 or old<0 or next==old: return
	var item = cards.pop_at(old)
	cards.insert(next,item)
	_layout()
	_assign(true,node)

func finish_reorder(node: Node3D, commit: bool) -> void:
	if commit: original_order = cards.duplicate()
	else:
		cards.assign(original_order)
	_layout()
	_assign(true,node)

func update_docked(names: Array, removed_index: int) -> void :
	if active_motion and active_motion.is_valid(): active_motion.kill()
	var pool: = cards.duplicate()
	if removed_index >= 0: pool.pop_at(removed_index).node.queue_free()
	var source: Transform3D = stack_order.back().home
	cards.clear()
	homes.clear()
	for art in names:
		var index: = pool.find_custom( func(entry): return entry.name == art)
		var entry: Dictionary
		if index >= 0: entry = pool.pop_at(index)
		else:
			var node: MeshInstance3D = table._card(self, art, source.origin, true)
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if map_inspection else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.global_transform = source
			entry = {"node": node, "name": art, "home": source, "visible_in_stack": false}
		entry.rank = cards.size()
		entry.node.show()
		cards.append(entry)
		homes.append(entry.home)
	for entry in pool: entry.node.queue_free()
	stack_order.assign(cards)
	original_order = cards.duplicate()
	ready_for_input = true
	_layout()
	_assign(true)

func retract_inspection(value: bool, held: Node3D, duration: float) -> void:
	if not map_inspection or not ready_for_input or closing or retracted == value: return
	retracted = value
	captions.visible = not value
	if shade_motion and shade_motion.is_valid(): shade_motion.kill()
	shade_motion = GameMotion.tween(self)
	shade_motion.tween_property(shade, "albedo_color:a", 0.0 if value else MAP_DIM, minf(duration, 0.18))
	for i in cards.size():
		var node: Node3D = cards[i].node
		if node == held: continue
		stop_shift(node)
		var goal: Transform3D = node.get_meta("slot_pose")
		if value:
			# These sheets are camera-facing. Keep their original depth and
			# expose a title strip without projecting onto the table plane.
			var center: Vector2 = poses[i].center
			center.y = get_viewport().get_visible_rect().end.y + poses[i].size.y * 0.30
			goal.origin = cam.project_position(center, (cam.global_position - goal.origin).dot(cam.global_basis.z))
		table._move_card_to(node, goal, duration)

func scroll(amount: float) -> void:
	if retracted or not ready_for_input or scroll_max<=0: return
	scroll_offset = clampf(scroll_offset+amount,0,scroll_max)
	_layout()
	_assign(true)

func close(animate: bool) -> void:
	var was_ready := ready_for_input
	ready_for_input = false
	closing = true
	if shade_motion and shade_motion.is_valid(): shade_motion.kill()
	if active_motion and active_motion.is_valid(): active_motion.kill()
	for shift in shifts.values():
		if shift.is_valid(): shift.kill()
	for card in cards:
		table._stop_card_motion(card.node)
	captions.hide()
	if not animate:
		_restore()
		return
	active_motion = GameMotion.tween(self).set_parallel(true)
	active_motion.tween_property(shade,"albedo_color:a",0,.28)
	# Restore the physical pile bottom-first, reversing the extraction.
	var gap := _opening_gap()
	var spread := gap*maxi(0,cards.size()-1)
	var duration := .618-minf(.20,spread)
	for i in stack_order.size():
		var card: Dictionary = stack_order[i]
		var open_pose: Transform3D = card.node.global_transform
		if card.node.has_meta("turn_from_back") and not was_ready: open_pose = card.node.get_meta("slot_pose")
		_pile_glide(active_motion,card.node,card.home,open_pose,duration,gap*i,false)
		if not card.visible_in_stack:
			active_motion.tween_callback(card.node.hide).set_delay(duration+gap*i)
	active_motion.tween_callback(_restore).set_delay(duration+spread if not cards.is_empty() else .28)

func _process(_delta: float) -> void:
	var changed := shadow_poses.size()!=stack_order.size()
	shadow_poses.resize(stack_order.size())
	shadow_visibility.resize(stack_order.size())
	for i in stack_order.size():
		var card: MeshInstance3D = stack_order[i].node
		var pose := card.global_transform
		var showing := card.is_visible_in_tree()
		if not shadow_poses[i].is_equal_approx(pose) or shadow_visibility[i]!=showing:
			shadow_poses[i] = pose
			shadow_visibility[i] = showing
			changed = true
	if not changed: return
	for i in stack_order.size():
		_update_overlap_shadows(i)

func _update_overlap_shadows(receiver_index: int) -> void:
	var receiver: MeshInstance3D = stack_order[receiver_index].node
	var pose := shadow_poses[receiver_index]
	var strengths := Vector3.ZERO
	# Keep shadows on the raised front faces, with a short reach in depth
	# so distant, detached cards cannot darken a neighbour.
	if shadow_visibility[receiver_index] and pose.basis.y.dot(cam.global_basis.z)>.86:
		var candidates: Array[Dictionary] = []
		var to_receiver := pose.affine_inverse()
		for i in shadow_poses.size():
			if i==receiver_index or not shadow_visibility[i]: continue
			var caster := shadow_poses[i]
			if pose.basis.y.dot(caster.basis.y)<.96: continue
			var local := to_receiver * caster
			var center := local.origin
			if center.y<=.012 or center.y>=SHADOW_REACH: continue
			if absf(center.x)>SIZE.x*1.32 or absf(center.z)>SIZE.y*1.26: continue
			var right := Vector2(local.basis.x.x,local.basis.x.z).normalized()
			var offset := Vector2(.036,.044)*(1.0 + center.y*2.0)
			if map_inspection:
				# Sun handles direction. Only darken the contact seam.
				offset = Vector2.ZERO
			var plane := Vector4(center.x+offset.x,center.z+offset.y,right.x,right.y)
			candidates.append({"plane":plane,"gap":center.y})
		candidates.sort_custom(func(a,b): return a.gap<b.gap)
		for i in mini(SHADOW_PLANES.size(),candidates.size()):
			var caster: Dictionary = candidates[i]
			receiver.set_instance_shader_parameter(SHADOW_PLANES[i],caster.plane)
			strengths[i] = (.60 if map_inspection else .29)*(1.0-smoothstep(.05,SHADOW_REACH,float(caster.gap)))
	receiver.set_instance_shader_parameter(&"fan_shadow_strength",strengths)

func _restore() -> void:
	for sheet in source_sheets:
		if is_instance_valid(sheet): sheet.show()
	table.contacts.set_pile_vacated(source_sheets,false)
	hide()
	closed.emit()
	queue_free()
