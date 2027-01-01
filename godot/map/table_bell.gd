extends RefCounted

# A small transparent stage keeps the same brass model above modal dimmers.
# Reuse it across screen redraws so an immediate command cannot cut off a press.
const Tray = preload("res://map/merchant_tray.gd")
const FX = preload("res://map/selection_fx.gd")
const Legend = preload("res://map/bell_text.gd")
const Motion = preload("res://game_motion.gd")
const StageLighting = preload("res://map/stage_lighting.gd")
var key_light: DirectionalLight3D
var fill_light: DirectionalLight3D
var bounce_light: DirectionalLight3D
var button: BellButton
var strike: AudioStreamPlayer

class BellButton extends Button:
	var screen
	var stage: SubViewport
	var projection: Node3D
	var ground := Transform2D.IDENTITY
	var bell_scale := 1.0
	var center := Vector2(76,50)
	var plate := Rect2(0,104,152,40)
	var engraving: Node2D
	var model: Node3D
	var striker: Node3D
	var wake: FX.Wake
	var legend: Legend
	var words := ""
	var age := 1.0
	var elevation := 0.0
	var light_slope := Vector2.ONE
	var glow := 0.0
	var hover := 0.0
	var action: Callable
	var carried: MeshInstance3D
	var masked := false
	var cursor_lamp: OmniLight3D

	func _stage_rect() -> Rect2:
		var unit := size.x / 152.0
		var raised := ground * center + Vector2.UP * 92.0 * elevation * unit * bell_scale
		var extent := Vector2.ONE*66*unit*bell_scale*(1.0+0.16*elevation)
		return Rect2(raised-extent,extent*2.0)

	func sync_cursor() -> void:
		var source: OmniLight3D = screen.lighting.cursor_metal
		var active := is_instance_valid(source) and source.visible and size.x > 0.
		if active:
			# Convert the same world-space lamp to this orthographic stage,
			# including the bell's actual scale and travel during the opening.
			var rect := _stage_rect()
			var projected := global_position + rect.get_center()
			var foot: Vector3 = screen.table._project(projected,screen.tabletop.L.PAPER_Y)
			var across: float = screen.table.cam.unproject_position(foot+Vector3.RIGHT).x-projected.x
			var ratio := across * stage.get_camera_3d().size / rect.size.x
			var at := projection.basis * (source.global_position-foot) * ratio
			var reach := source.omni_range*ratio
			active = at.length() < reach+1.6
			if active:
				var energy := source.light_energy * pow(ratio,source.omni_attenuation)
				if cursor_lamp.visible and cursor_lamp.position.is_equal_approx(at) and is_equal_approx(cursor_lamp.omni_range,reach) and is_equal_approx(cursor_lamp.light_energy,energy) and cursor_lamp.light_specular == source.light_specular: return
				cursor_lamp.position = at
				cursor_lamp.omni_range = reach
				cursor_lamp.light_energy = energy
				cursor_lamp.light_specular = source.light_specular
		if not active and not cursor_lamp.visible: return
		cursor_lamp.visible = active
		stage.render_target_update_mode = SubViewport.UPDATE_ONCE

	func _ready() -> void:
		var ink := ShaderMaterial.new()
		ink.shader = preload("res://map/bell_text.gdshader")
		material = ink
		RenderingServer.frame_pre_draw.connect(_project_drag)

	func _exit_tree() -> void:
		if RenderingServer.frame_pre_draw.is_connected(_project_drag):
			RenderingServer.frame_pre_draw.disconnect(_project_drag)

	func _project_drag() -> void:
		# Sample after all drag and return tweens, including the formation
		# handler which shares the table's grip but uses its own inputs.
		if not is_instance_valid(screen.table) or not is_instance_valid(legend): return
		var held: MeshInstance3D = screen.table.map_drag_card
		if is_instance_valid(held): carried = held
		var quad := PackedVector2Array()
		var overlap := false
		if is_visible_in_tree() and is_instance_valid(carried) and carried.is_visible_in_tree():
			quad = screen.table._face_quad(carried.global_transform)
			var bounds := Rect2(quad[0], Vector2.ZERO)
			for p in quad: bounds = bounds.expand(p)
			overlap = bounds.intersects(get_global_rect().grow(size.x * 0.25))
		if not overlap:
			if not is_instance_valid(held): carried = null
			if not masked: return
		masked = overlap
		# Legend shares this material; its two animated labels have their own.
		for layer in [self] + legend.get_children():
			var ink := layer.material as ShaderMaterial
			ink.set_shader_parameter("viewport_span",get_viewport_rect().size if masked else Vector2.ZERO)
			if masked:
				ink.set_shader_parameter("top_edge",Vector4(quad[0].x,quad[0].y,quad[1].x,quad[1].y))
				ink.set_shader_parameter("bottom_edge",Vector4(quad[2].x,quad[2].y,quad[3].x,quad[3].y))

	func _has_point(point: Vector2) -> bool:
		var p := ground.affine_inverse() * point
		return plate.has_point(p) or p.distance_to(center) <= 50.0*bell_scale

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			release()
			return
		sync_cursor()
		var prev := glow
		var prior := hover
		glow = FX.advance_fade(glow, not disabled, delta)
		hover = move_toward(hover, 1.0 if is_hovered() and not disabled else 0.0, delta * 9.0)
		if prev != glow or prior != hover: queue_redraw()
		if age < 0.46:
			age = minf(0.46, age + delta)
			var envelope := 1.0 - smoothstep(0.0,0.46,age)
			model.rotation.z = 0.115 * sin(age * 43.0) * envelope
			striker.position.y = -0.18 * sin(PI * minf(age / 0.15,1.0))
			stage.render_target_update_mode = SubViewport.UPDATE_ONCE
		if not disabled and FX.Feel.values.field_sand > 0 and FX.Feel.values.density_fx > 0:
			if not is_instance_valid(wake):
				wake = FX.Wake.new(true)
				screen.add_child(wake)
			# The same sand as legal destinations, confined to the engraved plate.
			var guide := PackedVector2Array()
			for corner in [plate.position,plate.position+Vector2(152,0),plate.end,plate.position+Vector2(0,40)]:
				guide.append(position + ground * corner)
			wake.follow_guide(screen,guide,INF,hover,glow)
		else: release()

	func release() -> void:
		if is_instance_valid(wake): wake.finish()
		wake = null

	func _draw() -> void:
		draw_set_transform_matrix(ground)
		var radius := 46.0*bell_scale
		# Keep the contact on the tabletop while the bell is carried above it.
		var contact: float = exp(-5.0*elevation)*screen.lighting.contact_strength
		var cast: float = screen.table.sun.shadow_opacity
		# The bell is composited over the table. Broaden this projected
		# penumbra with the same sun diameter and filter as the 3D board.
		var sun: DirectionalLight3D = screen.table.sun
		var gap := (10.0+elevation*92.0)*bell_scale
		var spread := .5*sun.shadow_blur+gap*(1.+light_slope.length_squared())*tan(deg_to_rad(sun.light_angular_distance))
		for i in 10:
			draw_circle(center+Vector2(1,2),radius+i*0.55,Color(0.08,0.04,0.01,0.11*contact))
			draw_circle(center+light_slope*gap,radius+spread*(i/9.-.5),Color(0.08,0.04,0.01,0.035*cast/(1.0+elevation*3.0)))
		var light := Color("#ffd48b")
		light.a = glow * minf(1.0,FX.Feel.values.glow * (0.75 + 0.25 * hover))
		if glow > 0:
			for i in 6:
				draw_arc(center,radius+i,0,TAU,80,Color(light,light.a * 0.13),3.0,true)
			draw_arc(center,radius+1,0,TAU,80,light,FX.Feel.values.rim_px,true)
		draw_set_transform_matrix(Transform2D.IDENTITY)
		draw_texture_rect(stage.get_texture(),_stage_rect(),false)
		draw_set_transform_matrix(ground)
		var rim := StyleBoxFlat.new()
		rim.set_corner_radius_all(5)
		rim.set_border_width_all(2)
		rim.border_color = Color("#482511")
		rim.bg_color = Color("#bf8d46")
		rim.shadow_size = 5
		rim.shadow_offset = Vector2(2,3)
		rim.shadow_color = Color(0.1,0.045,0.02,0.55)
		draw_style_box(rim,plate)
		# Reuse the tray's chased corner band and worn brass well.
		draw_texture_rect_region(Tray.ENGRAVING,plate.grow(-2),Rect2(118,79,563,64),Color(1.25,1.12,1.05))
		draw_texture_rect_region(Tray.BRASS,plate.grow_individual(-17,-6,-17,-6),Rect2(50,350,500,120),Color(1.25,1.19,1.08))
		draw_rect(plate.grow(-2),Color("#ffdc92"),false,1)
		draw_rect(plate.grow_individual(-16,-5,-16,-5),Color("#573819"),false,1)
		for x in [9,143]:
			for y in [8,20,32]:
				var at := plate.position + Vector2(x,y)
				draw_set_transform_matrix(ground * Transform2D(PI*0.25,at))
				draw_rect(Rect2(-3,-3,6,6),Color("#5c3312"),false,1.25)
				draw_circle(Vector2.ZERO,1.65,Color("#ffe0a0"))
		draw_set_transform_matrix(ground)
		if glow > 0:
			rim.draw_center = false
			rim.shadow_offset = Vector2.ZERO
			rim.shadow_color = Color(light,light.a * 0.85)
			rim.shadow_size = 8
			rim.border_color = light
			draw_style_box(rim,plate.grow(2))

func clear() -> void:
	if not is_instance_valid(button): return
	button.hide()
	button.release()
	button.action = Callable()

func build(s, words: String, enabled: bool, activate: Callable) -> void:
	if not is_instance_valid(button):
		button = BellButton.new()
		button.name = "TableBell"
		button.screen = s
		s.add_child(button)
		_clear_button(button)
		button.pressed.connect(_activate)
		strike = AudioStreamPlayer.new()
		strike.stream = preload("res://sounds/table_bell.wav")
		strike.volume_db = -15.0
		button.add_child(strike)
		_stage()
		button.legend = Legend.new()
		button.legend.material = button.material
		button.legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.engraving = Node2D.new()
		button.add_child(button.engraving)
		button.engraving.add_child(button.legend)
	button.action = activate
	_place(s)
	button.show()
	s.move_child(button,-1)
	update_state(words,enabled)

# Keep the bell in the clear lane between the right order fan and torn paper.
# Project the table's three local axes at its foot. The transparent stage then
# sees the same tilt and off-centre perspective as the other tabletop pieces.
func _place(s) -> void:
	var top = s.tabletop
	var cam: Camera3D = top.cam
	var anchor: Vector2 = top.point(Vector2(1500,450))
	anchor.y = top.field_y
	var framing = s.battle_transition
	if s.rules.state.phase == "battle" and framing.progress > 0.0:
		var lane: Vector3 = framing.field + Vector3.RIGHT*top.L.WORLD_CARD.x*framing.COLUMN_GAP
		anchor = anchor.lerp(cam.unproject_position(lane),framing.progress)
	var foot: Vector3 = s.table._project(anchor,top.L.PAPER_Y)
	var across := cam.unproject_position(foot + Vector3.RIGHT) - anchor
	var step := 0.01
	var down := (cam.unproject_position(foot + Vector3.BACK*step) - anchor) / step
	var base: float = top.span.x / top.L.SIZE.x * across.x
	var scale: float = s.hover_preview.tuning.opening.bell_size * 0.01
	# Keep the foot on its mark. Fit the legend independently so it stays
	# readable at small sizes and never caps the diameter of the bell.
	var unit := base * clampf(scale,.85,1.)
	var diameter_unit := base * scale
	if framing.progress <= 0.0:
		var available: float = top.point(Vector2(1579,450)).x - anchor.x
		var skew := absf(down.x/across.x)
		diameter_unit = minf(diameter_unit, available/(46.*sqrt(1.+skew*skew)))
		unit = minf(unit,(available-50.*diameter_unit*skew)/(76.+44.*skew))
	button.bell_scale = diameter_unit / maxf(.001,unit)
	button.center.y = 50.*button.bell_scale
	button.plate.position.y = button.center.y*2.+4.
	var basis := cam.global_basis.inverse()
	var ray := basis * (foot - cam.global_position)
	var shear := Basis(Vector3.RIGHT,Vector3.UP,Vector3(-ray.x/ray.z,-ray.y/ray.z,1))
	button.projection.basis = shear * basis
	button.stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	button.size = button.plate.end * unit
	button.ground = Transform2D(Vector2.RIGHT, down/across.x, Vector2.ZERO)
	button.engraving.transform = button.ground
	button.ground = button.ground.scaled(Vector2.ONE*unit)
	button.position = anchor - button.ground * button.center
	button.legend.position = button.plate.position * unit
	button.legend.size = button.plate.size * unit
	button.queue_redraw()

func _activate() -> void:
	if not button.disabled and button.action.is_valid(): button.action.call()

func update_state(words: String, enabled: bool) -> void:
	if not is_instance_valid(button): return
	if button.words != words:
		button.words = words
		button.legend.set_words(words)
		button.queue_redraw()
	button.disabled = not enabled
	button.accessibility_name = words if words else "Table bell"
	button.tooltip_text = words + "  [Space]" if enabled else ""
	button.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if enabled else Control.CURSOR_ARROW

func ring() -> void:
	if not is_instance_valid(button): return
	if not Motion.skip_visuals(): button.age = 0.0
	if Motion.enabled("battle_sounds") and DisplayServer.get_name() != "headless":
		strike.play()

func sync_lighting(screen) -> void:
	if not is_instance_valid(key_light): return
	StageLighting.copy(key_light,screen.table.sun)
	StageLighting.copy(fill_light,screen.lighting.ceiling)
	StageLighting.copy(bounce_light,screen.lighting.bounce)
	_sync_shadow()
	button.stage.render_target_update_mode = SubViewport.UPDATE_ONCE

func _sync_shadow() -> void:
	var ray := -key_light.basis.z
	button.light_slope = Vector2(ray.x,ray.z)/maxf(.25,-ray.y)
	button.queue_redraw()

func _stage() -> void:
	var stage := SubViewport.new()
	stage.size = Vector2i(288,288)
	stage.transparent_bg = true
	stage.own_world_3d = true
	stage.msaa_3d = Viewport.MSAA_4X
	stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	button.add_child(stage)
	button.stage = stage
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.87
	camera.environment = button.screen.table.cam.environment
	if not camera.environment:
		camera.environment = button.screen.table.get_node("WorldEnvironment").environment
	stage.add_child(camera)
	camera.position = Vector3.BACK*5
	button.projection = Node3D.new()
	stage.add_child(button.projection)
	button.cursor_lamp = preload("res://map/cursor_lamp.gd").make(stage,"CursorBell",1)
	key_light = DirectionalLight3D.new()
	fill_light = DirectionalLight3D.new()
	bounce_light = DirectionalLight3D.new()
	for light in [key_light,fill_light,bounce_light]:
		button.projection.add_child(light)
	sync_lighting(button.screen)
	button.model = _bell(button.projection)

func _clear_button(button: Button) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.flat = true
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state,empty)

func _bell(stage: Node3D) -> Node3D:
	var assembly := preload("res://art/map/table/service-bell.glb").instantiate() as Node3D
	assembly.name = "ServiceBell"
	var metal := Tray.Brass.planished(preload("res://map/bell_brass.gdshader"))
	var names := ["BellShell", "BellPlate", "Striker"]
	for i in names.size():
		var part := assembly.find_child(names[i],true,false) as MeshInstance3D
		part.material_override = metal
		part.set_instance_shader_parameter("bell_part",i)
		if names[i] == "Striker": button.striker = part
	stage.add_child(assembly)
	return assembly
