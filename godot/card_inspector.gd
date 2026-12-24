extends ColorRect

const GameMotion = preload("res://game_motion.gd")
const CardPrint = preload("res://card_print_view.gd")
const Hud = preload("res://game_hud_style.gd")
const Stock = preload("res://card_stock.gd")


signal dismissed
signal chosen(action_id: String, node: Node3D, screen_center: Vector2)

const OPEN_TIME = 0.533
const CLOSE_TIME = 0.521
const ASPECT = 1037.0 / 750.0
const DIM = Color(0.048, 0.032, 0.02, 0.62)
const GOLD = Color("#ebc675")
const PAPER = Color("#f4ead2")

var face: = Polygon2D.new()
var side: = PanelContainer.new()
var scroll: = ScrollContainer.new()
var body: = VBoxContainer.new()
var table
var source: Dictionary
var home: = PackedVector2Array()
var reading: = PackedVector2Array()
var moves: Array
var closing: = false
var tween: Tween
var pressing: = false
var dragging: = false
var drag_start_quad: = PackedVector2Array()
var start: = Vector2.ZERO
var grip: = Vector2.ZERO
var touch_id: = -1
var close_button: = Button.new()
var controls: Array[Control] = []
var has_art: = true
var ready_to_layout: = false
var face_aspect: = ASPECT
var physical_card: MeshInstance3D
var saved_shadows: GeometryInstance3D.ShadowCastingSetting
var saved_overlays := {}

func display(board, origin: Dictionary, title: String, description: String, art_path: String, options: Array, notes: Array, glossary: Dictionary):
	table = board
	source = origin
	face_aspect = origin.get("height_to_width", ASPECT)
	moves = options
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(DIM, 0)
	add_child(face)
	has_art = art_path != "" and ResourceLoader.exists(art_path)
	if origin.get("physical", false) and is_instance_valid(origin.get("node")):
		physical_card = origin.node
		face.hide()
		material = ShaderMaterial.new()
		material.shader = preload("res://inspection_dim.gdshader")
		saved_shadows = physical_card.cast_shadow
		physical_card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		table._show_hover(null)
		table._stop_card_motion(physical_card)
		# A HUD label would otherwise draw over the lifted 3D print.
		for overlay in origin.get("overlays", []):
			if is_instance_valid(overlay):
				saved_overlays[overlay] = overlay.modulate
				overlay.modulate.a = 0.0
	else:
		face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		face.texture = load(art_path) if origin.get("use_provided_art", false) and has_art else CardPrint.texture(title, true)
		face.material = CardPrint.reading_material()
		var tex_size: = face.texture.get_size()
		face.uv = _quad(Rect2(Vector2.ZERO, tex_size))

	add_child(side)
	side.add_theme_stylebox_override("panel", Hud.band(16, 12))
	side.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(body)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 9)
	var header = HBoxContainer.new()
	body.add_child(header)
	var heading = _label(title, 20, PAPER)
	heading.add_theme_color_override("font_color", Hud.BRASS)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	close_button.text = "×"
	close_button.tooltip_text = "Close card"
	close_button.accessibility_name = close_button.tooltip_text
	Hud.apply(close_button, "quiet", true)
	close_button.custom_minimum_size.x = 36
	close_button.add_theme_font_size_override("font_size", 20)
	close_button.pressed.connect(close_animated)
	header.add_child(close_button)
	controls.append(close_button)
	var ordered_moves: = moves.filter( func(a): return a.enabled) + moves.filter( func(a): return not a.enabled)
	for a in ordered_moves:
		var button = Button.new()
		button.text = _caption(a)
		button.disabled = not a.enabled
		if button.disabled and a.get("reason", "") != "":
			button.text += "\n" + str(a.reason)
		button.custom_minimum_size.y = 44
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		Hud.apply(button, "primary" if a.enabled and a.kind == "buy" else "secondary", true)
		button.pressed.connect(_choose.bind(a))
		body.add_child(button)
		if not button.disabled: controls.append(button)
	for line in notes:
		body.add_child(_label(line, 14, GOLD))
	if not has_art and description != "":
		body.add_child(_label(description, 15, PAPER))
	var keywords = glossary.cards.get(title, [])
	for mini in [false, true]:
		var first = true
		for key in keywords:
			if str(key).begins_with("c:") != mini: continue
			if first:
				if not mini: body.add_child(HSeparator.new())
				body.add_child(_label("Related cards and tokens" if mini else "Keywords", 12, GOLD))
				first = false
			var item = glossary.entries[key]
			if mini:
				body.add_child(_label(item.name, 14, GOLD))
				body.add_child(_label(item.text, 13, PAPER))
			else:
				var text_label = RichTextLabel.new()
				text_label.bbcode_enabled = true
				text_label.fit_content = true
				text_label.scroll_active = false
				text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				text_label.add_theme_font_size_override("normal_font_size", 14)
				text_label.add_theme_font_size_override("bold_font_size", 14)
				text_label.add_theme_font_override("normal_font", Hud.TYPE)
				text_label.add_theme_font_override("bold_font", Hud.TYPE)
				text_label.add_theme_color_override("default_color", PAPER)
				text_label.text = "[color=#ebc675][b]%s[/b][/color]  %s" % [item.name, item.text]
				body.add_child(text_label)
	ready_to_layout = true
	_layout()
	home = source.get("quad", PackedVector2Array())
	if home.size() != 4:
		home = reading.duplicate()
	if not physical_card and is_instance_valid(source.get("node")):
		table.park_inspection_source(source.node, source.rest_pose)
	close_button.grab_focus()
	_start_tween()
	side.modulate.a = 0
	_animate_quad(home, reading, OPEN_TIME)
	tween.parallel().tween_property(self, "color", DIM, 0.52)
	tween.parallel().tween_property(side, "modulate:a", 1.0, 0.14).set_delay(0.145)
	resized.connect(_resized)
	body.minimum_size_changed.connect(_size_side)
	for i in controls.size():
		var current: Control = controls[i]
		current.focus_next = current.get_path_to(controls[(i + 1) % controls.size()])
		current.focus_previous = current.get_path_to(controls[posmod(i - 1, controls.size())])

func _caption(a: Dictionary) -> String:
	if a.kind == "sell":
		return "Sell for %d Water%s" % [a.price, " · "+str(a.role) if a.get("role","") != "" else ""]
	if a.kind == "buy":
		var text = "Buy for %d Water" % a.price
		if a.get("role","") != "": text += " · " + str(a.role)
		if a.get("attachment","") != "": text += " · " + str(a.attachment)
		return text
	return str(a.label)

func _label(words: String, pixels: int, tint: Color) -> Label:
	var label = Label.new()
	label.text = words
	label.add_theme_font_override("font",Hud.TYPE)
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _quad(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position,rect.position+Vector2(rect.size.x,0),rect.end,rect.position+Vector2(0,rect.size.y)])

func _center(q: PackedVector2Array) -> Vector2:
	return (q[0]+q[1]+q[2]+q[3])*.25

func _layout():
	var bounds = size
	var narrow = bounds.x < 555
	var width_limit: = 520.0 if face_aspect < 1.0 else 322.0
	var width = minf(width_limit, minf((bounds.y - 64.0) / face_aspect, (bounds.x - 72.0) * 0.52))
	var width_side = minf(280, bounds.x * 0.39)
	var gap = clampf(bounds.x * 0.021, 14.0, 30.0)
	var origin = Vector2((bounds.x - width - width_side - gap) * 0.5, (bounds.y - width * face_aspect) * 0.5)
	if narrow:
		width = minf(bounds.x - 40, (bounds.y * 0.59) / face_aspect)
		width_side = bounds.x - 40
		origin = Vector2((bounds.x - width) * 0.5, 12)
		side.position.x = 20
	else:
		side.position.x = origin.x + width + gap
	reading = _quad(Rect2(origin, Vector2(width, width * face_aspect)))
	side.size.x = width_side
	_size_side()

func _size_side():
	if not ready_to_layout or reading.size()!=4: return
	var narrow = size.x<555
	var max_height = (size.y-reading[2].y-28) if narrow else size.y-40
	side.size.y = clampf(body.get_combined_minimum_size().y+32.0,72,maxf(72,max_height))
	side.position.y = reading[2].y+12 if narrow else (size.y-side.size.y)*.5

func _resized():
	if not ready_to_layout or closing: return
	_layout()
	if not dragging:
		_stop_tween()
		_position_face(reading)
		color = DIM
		side.modulate.a = 1

func _stop_tween():
	if tween and tween.is_valid(): tween.kill()

func _start_tween():
	_stop_tween()
	tween = GameMotion.tween(self)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _reading_pose(q: PackedVector2Array) -> Transform3D:
	# Project onto a plane between the camera and the source. The front
	# surface, not the middle of the stock, should align with the target.
	var cam: Camera3D = table.cam
	var view := cam.global_basis
	var depth: float = view.z.dot(cam.global_position - source.rest_pose.origin) * 0.48
	var center := cam.project_position(_center(q), depth)
	var width := cam.project_position(q[0], depth).distance_to(cam.project_position(q[1], depth))
	var height := cam.project_position(q[0], depth).distance_to(cam.project_position(q[3], depth))
	var basis := Basis(view.x * (width / Stock.FACE_SIZE.x), view.z, -view.y * (height / Stock.FACE_SIZE.y))
	return Transform3D(basis, center - view.z * (Stock.CARD_THICKNESS * 0.5))

func _set_pose(pose: Transform3D) -> void:
	if not is_instance_valid(physical_card): return
	physical_card.global_transform = pose
	face.polygon = table._face_quad(pose)
	material.set_shader_parameter("corners", face.polygon)

func _position_face(q: PackedVector2Array) -> void:
	if is_instance_valid(physical_card): _set_pose(_reading_pose(q))
	else: face.polygon = q

func _animate_quad(from: PackedVector2Array, to: PackedVector2Array, seconds: float, returning := false):
	if is_instance_valid(physical_card):
		var before := physical_card.global_transform
		var after: Transform3D = source.rest_pose if returning else _reading_pose(to)
		_set_pose(before)
		tween.tween_method(func(t: float): _set_pose(before.interpolate_with(after, t)), 0.0, 1.0, seconds)
		return
	face.polygon = from
	tween.tween_method(func(t: float):
		var q = PackedVector2Array()
		for i in 4:
			q.append(from[i].lerp(to[i],t))
		face.polygon = q
	,0.0,1.0,seconds)

func close_animated():
	if closing: return
	closing = true
	if is_instance_valid(source.get("node")):
		home = table._face_quad(source.rest_pose)
	pressing = false
	_start_tween()
	_animate_quad(face.polygon,home,CLOSE_TIME,true)
	tween.parallel().tween_property(self,"color",Color(DIM,0),CLOSE_TIME)
	tween.parallel().tween_property(side,"modulate:a",0.0,0.14)
	tween.tween_callback(func(): dismissed.emit())

func release_source():
	_targets(false)
	if tween and tween.is_valid(): tween.kill()
	for overlay in saved_overlays:
		if is_instance_valid(overlay): overlay.modulate = saved_overlays[overlay]
	saved_overlays.clear()
	if is_instance_valid(physical_card):
		physical_card.cast_shadow = saved_shadows
		physical_card = null
	if is_instance_valid(source.get("node")):
		table.restore_inspection_source(source.node,source.rest_pose)

func _targets(show_guides: bool):
	# Bring the destination labels back while aiming a purchase.
	if not moves.is_empty():
		for overlay in saved_overlays:
			if is_instance_valid(overlay):
				overlay.modulate.a = saved_overlays[overlay].a if show_guides else 0.0
	if table.has_method("inspection_targets"):
		table.inspection_targets(show_guides,moves.any(func(a): return a.enabled and a.kind=="buy"),moves.any(func(a): return a.enabled and a.kind in ["sell","transfer"]))

func _choose(action):
	if closing or not action.enabled: return
	_targets(false)
	var center = _center(face.polygon)
	if action.kind in ["buy","sell","transfer"] and is_instance_valid(source.get("node")) and table.has_method("inspection_handoff_quad"):
		closing = true
		_start_tween()
		_animate_quad(face.polygon,table.inspection_handoff_quad(center),.18)
		tween.parallel().tween_property(self,"color",Color(DIM,0),.18)
		tween.parallel().tween_property(side,"modulate:a",0.0,.14)
		tween.tween_callback(func(): chosen.emit(str(action.id),source.node if is_instance_valid(source.get("node")) else null,center))
	else:
		chosen.emit(str(action.id),source.node if is_instance_valid(source.get("node")) else null,center)

func _drop_options(point: Vector2) -> Array:
	if not table.has_method("inspector_drop_at"): return []
	var zone = source.drop_zone.call(point) if source.has("drop_zone") else table.inspector_drop_at(point)
	var options = []
	for a in moves:
		if not a.enabled: continue
		if a.kind == "sell" and zone == "discard": options.append(a)
		elif a.kind == "transfer" and a.dest == zone: options.append(a)
		elif a.kind == "buy" and zone in ["own","Offense","Defense"]:
			if zone == "own" or a.get("role","") in ["",zone]:
				options.append(a)
	return options

func _input(event: InputEvent):
	if not ready_to_layout or not is_visible_in_tree(): return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_animated()
		return
	if closing: return
	var point: Vector2
	var press = false
	var release = false
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT or touch_id >= 0: return
		point = event.position
		press = event.pressed
		release = not press
	elif event is InputEventScreenTouch:
		if touch_id >= 0 and touch_id != event.index: return
		point = event.position
		press = event.pressed
		release = not press
	elif event is InputEventMouseMotion:
		if not pressing or touch_id >= 0: return
		point = event.position
	elif event is InputEventScreenDrag:
		if event.index != touch_id: return
		point = event.position
	else:
		return
	if press:
		if side.get_global_rect().has_point(point): return
		get_viewport().set_input_as_handled()
		if not Geometry2D.is_point_in_polygon(point, face.polygon):
			close_animated()
			return
		pressing = true
		start = point
		drag_start_quad = face.polygon.duplicate()
		grip = point - _center(face.polygon)
		if event is InputEventScreenTouch: touch_id = event.index
		return
	if not pressing: return
	get_viewport().set_input_as_handled()
	if not release and (dragging or point.distance_to(start) > 8):
		if not dragging:
			dragging = true
			_stop_tween()
			_targets(true)
		var progress = smoothstep(7.0, 115.0, point.distance_to(start))
		var physical_width = clampf(home[0].distance_to(home[1]), 74, 154)
		var center = point - grip * lerpf(1.0, physical_width / maxf(1, reading[1].x - reading[0].x), progress)
		var target: PackedVector2Array
		if face_aspect >= 1.0 and table.has_method("inspection_handoff_quad"):
			target = table.inspection_handoff_quad(center)
		else:
			var physical_size = Vector2(physical_width, physical_width * face_aspect)
			target = _quad(Rect2(center - physical_size * 0.5, physical_size))
		var q: = PackedVector2Array()
		for i in 4:
			q.append((drag_start_quad[i] + point - start).lerp(target[i], progress))
		_position_face(q)
		color = Color(DIM, lerpf(DIM.a, 0.12, progress))
		side.modulate.a = 1.0 - progress
		return
	if release:
		pressing = false
		touch_id = -1
		if dragging:
			dragging = false
			_targets(false)
			var options = _drop_options(point)
			if options.size() == 1:
				_choose(options[0])
			else:
				_start_tween()
				_animate_quad(face.polygon, reading, 0.24)
				tween.parallel().tween_property(side, "modulate:a", 1.0, 0.18)
				tween.parallel().tween_property(self, "color", DIM, 0.2)
