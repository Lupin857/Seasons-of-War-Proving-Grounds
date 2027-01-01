extends RefCounted

# Keep all receivers under the same daylight direction, even during F6 scrubbing.
var contact_strength := 1.0
var transmission := Vector4.ZERO
var drift := 0.
var phase := 0.
var bounce: DirectionalLight3D
var ceiling: DirectionalLight3D
var key: DirectionalLight3D
var saved := {}
var effects := preload("res://map/table_light_effects.gd").new()
const CursorLamp = preload("res://map/cursor_lamp.gd")
var cursor_metal: OmniLight3D
var cursor_cards: OmniLight3D
var cursor_hand: OmniLight3D
var cursor_radius := 0.
var cursor_height := 0.
var cursor_inside := true

func reflect_cursor(point: Vector2, span: Vector2) -> void:
	if not is_instance_valid(cursor_metal): return
	var active := cursor_inside and cursor_radius > 0. and Rect2(Vector2.ZERO,span).has_point(point)
	cursor_metal.visible = active
	cursor_cards.visible = active and cursor_cards.light_energy > 0.
	cursor_hand.visible = cursor_cards.visible
	if not active: return
	var cam: Camera3D = camera_table.cam
	var eye := cam.project_ray_origin(point)
	var ray := cam.project_ray_normal(point)
	# The reach and height controls are in reference pixels at the paper.
	var unit := 2.*cam.global_position.y*tan(deg_to_rad(cam.fov)*.5) / (1080.*cam.global_basis.z.y)
	var plane := cursor_height * unit
	var range_3d := cursor_radius * unit
	var position := eye + ray * ((plane-eye.y)/ray.y)
	CursorLamp.place(cursor_metal,position,range_3d)
	if not cursor_cards.visible: return
	CursorLamp.place(cursor_cards,position,range_3d)
	# The enlarged hand is a second physical plane much closer to the lens.
	# Carry the same source along the pointer ray and limit its reach so
	# resting cards never receive a second reflection from the hand.
	var hand_height := .45 * eye.y + plane * .8
	var hand_range := minf(.85*range_3d,hand_height*.75)
	CursorLamp.place(cursor_hand,eye + ray*((hand_height-eye.y)/ray.y),hand_range)

func _fill(screen, title: String, pitch: float, tint: Color) -> DirectionalLight3D:
	var lamp := DirectionalLight3D.new()
	lamp.name = title
	lamp.rotation_degrees.x = pitch
	lamp.light_color = tint
	lamp.light_specular = 0.
	lamp.shadow_enabled = false
	screen.table.add_child(lamp)
	return lamp

func apply(screen) -> void:
	var cfg: Dictionary = screen.hover_preview.tuning.lighting
	preload("res://map/wear_finish.gd").configure(cfg)
	var enabled := bool(cfg.light_enabled)
	RenderingServer.global_shader_parameter_set("oasis_card_direction",Vector3(cfg.light_window_offset,cfg.light_window_angle,cfg.light_window_rest))
	RenderingServer.global_shader_parameter_set("oasis_case_finish",Vector4(cfg.light_case_value,cfg.light_case_nap,cfg.light_case_brass,cfg.light_case_cut))
	RenderingServer.global_shader_parameter_set("oasis_furl",Vector4(cfg.light_furl,cfg.light_furl_width,cfg.light_fold_smooth,cfg.light_sky_mix) if enabled else Vector4(0.,1.,0.,0.))
	var viewport: Viewport = screen.get_viewport()
	if viewport.msaa_3d != int(cfg.light_msaa):
		viewport.msaa_3d = int(cfg.light_msaa) as Viewport.MSAA
	var sun: DirectionalLight3D = screen.table.sun
	var env: Environment = screen.map_environment
	var angle := float(cfg.light_angle) if enabled else 54.
	if not is_instance_valid(ceiling):
		key = sun
		for property in ["shadow_opacity","shadow_normal_bias","light_angular_distance","shadow_blur","directional_shadow_max_distance","directional_shadow_fade_start"]:
			saved[property] = sun.get(property)
		ceiling = _fill(screen,"CanvasFill",-90.,Color("#fffefb"))
		bounce = _fill(screen,"SandBounce",32.,Color("#ffce98"))
		cursor_metal = CursorLamp.make(screen.table,"CursorMetal",CursorLamp.BRASS)
		cursor_cards = CursorLamp.make(screen.table,"CursorCards",CursorLamp.CARD)
		cursor_hand = CursorLamp.make(screen.table,"CursorHand",CursorLamp.CARD)
	var mode: int = screen.hover_preview.tuning.diagnostic if enabled else 0
	camera_table = screen.table if enabled else null
	cursor_radius = cfg.light_cursor_radius if enabled and mode == 0 and cfg.light_cursor_strength > 0. else 0.
	cursor_height = cfg.light_cursor_height
	cursor_metal.light_energy = .22*cfg.light_cursor_strength
	cursor_cards.light_energy = cursor_metal.light_energy*cfg.light_cursor_cards
	cursor_hand.light_energy = cursor_cards.light_energy*.5
	cursor_metal.light_specular = 3.*cfg.light_cursor_gloss
	cursor_cards.light_specular = cursor_metal.light_specular
	cursor_hand.light_specular = cursor_cards.light_specular
	reflect_cursor(viewport.get_mouse_position(),viewport.get_visible_rect().size)
	var axis := Vector3(tan(deg_to_rad(cfg.light_glint_x)),tan(deg_to_rad(cfg.light_glint_y)),1.).normalized()
	axis /= pow(deg_to_rad(maxf(1.,cfg.light_glint_width)),2.)
	var strength := float(cfg.light_glint) if enabled and mode not in [1,2,6] else 0.
	RenderingServer.global_shader_parameter_set("oasis_brass_window",Vector4(axis.x,axis.y,axis.z,strength))
	var blend := float(cfg.light_brass_mix) if enabled and mode not in [1,2,6] else 0.
	var roll := deg_to_rad(float(cfg.light_brass_rotation))
	RenderingServer.global_shader_parameter_set("oasis_brass_turn",Vector2(cos(roll),sin(roll)))
	RenderingServer.global_shader_parameter_set("oasis_brass_env",Vector4(blend,cfg.light_brass_strength,cfg.light_brass_blur,cfg.light_brass_contrast))
	RenderingServer.global_shader_parameter_set("oasis_brass_finish",Vector4(cfg.light_brass_grain,cfg.light_brass_polish,cfg.light_brass_patina,cfg.light_brass_tray))
	var direction := float(cfg.light_direction) if enabled else -145.
	sun.rotation_degrees = Vector3(-angle,direction,0)
	var cast := float(cfg.light_cast) if enabled else 1.
	if mode in [2,3,5]: cast = 0.
	sun.shadow_opacity = cast if enabled else saved.shadow_opacity
	last_lens = Vector3.ZERO
	sun.directional_shadow_fade_start = .99 if enabled else saved.directional_shadow_fade_start
	if enabled: _fit_shadows()
	else: sun.directional_shadow_max_distance = saved.directional_shadow_max_distance
	sun.shadow_normal_bias = cfg.light_bias if enabled else saved.shadow_normal_bias
	sun.light_angular_distance = (cfg.light_source if cfg.light_soft else 0.) if enabled else saved.light_angular_distance
	sun.shadow_blur = cfg.light_soft_blur if enabled else saved.shadow_blur
	sun.light_color = Color.WHITE.lerp(Color("#fff3e2"),cfg.light_warmth if enabled else 1.)
	sun.light_energy = cfg.light_energy if enabled else .76
	env.ambient_light_energy = cfg.light_fill if enabled else .44
	if mode == 2: sun.light_energy = 0.
	if mode == 1: env.ambient_light_energy = 0.
	# Reserve part of the old uniform fill for a diffuse overhead source.
	ceiling.light_energy = env.ambient_light_energy*.35 if enabled else 0.
	env.ambient_light_energy -= ceiling.light_energy
	bounce.light_energy = cfg.light_bounce if enabled and mode != 1 else 0.
	env.ssao_enabled = enabled and mode not in [4,5] and cfg.light_ssao and cfg.light_occlusion > 0.
	env.ssao_radius = cfg.light_ssao_radius
	env.ssao_intensity = cfg.light_occlusion
	env.ssao_power = cfg.light_ssao_power
	env.ssao_detail = cfg.light_ssao_detail
	env.ssil_enabled = enabled and mode == 0 and cfg.light_ssil
	env.ssil_radius = cfg.light_ssil_radius
	env.ssil_intensity = cfg.light_ssil_intensity
	env.ssil_sharpness = cfg.light_ssil_sharpness
	effects.apply(screen,cfg,enabled,mode)
	contact_strength = 0. if mode in [4,5] else (float(cfg.light_contact) if enabled else 1.)
	screen.table_bell.sync_lighting(screen)
	screen.hover_preview.view.sync_lighting(sun,ceiling,bounce,cfg if enabled and mode == 0 else {})
	preload("res://map/tile_stock.gd").set_bow_scale(screen.get_tree(),cfg.light_bow if enabled else 0.,cfg.light_wear * cfg.light_edges if enabled else 0.)
	RenderingServer.global_shader_parameter_set("oasis_surface_marks",Vector3(cfg.light_smudge_color,cfg.light_pockmarks,cfg.light_specks))
	RenderingServer.global_shader_parameter_set("oasis_scratch_detail",Vector2(cfg.light_scratch_visible,cfg.light_scratch_depth))
	RenderingServer.global_shader_parameter_set("oasis_card_window",Vector4(cfg.light_window_mix,cfg.light_window_width,cfg.light_window_gaps,cfg.light_window_power) if enabled else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_paper_detail",Vector4(cfg.light_paper_parallax,cfg.light_paper_steps,cfg.light_paper_select,cfg.light_paper_creases) if enabled else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_wood_detail",Vector4(cfg.light_walnut_mix,cfg.light_walnut_polish,cfg.light_walnut_scuff,cfg.light_walnut_parallax) if enabled else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_rug_detail",Vector4(cfg.light_fabric_mix,cfg.light_fabric_weave,cfg.light_fabric_binding,cfg.light_fabric_variation) if enabled else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_scratches",Vector4(cfg.light_micro,cfg.light_hairline,cfg.light_surface,cfg.light_deep))
	RenderingServer.global_shader_parameter_set("oasis_depth_tests",Vector4(cfg.light_tray_depth,cfg.light_thread_depth,cfg.light_fold_depth,cfg.light_wood_finish) if enabled else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_wear",Vector4(cfg.light_scratch,cfg.light_smudge,cfg.light_edges,cfg.light_wear) if enabled else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_finish",Vector4(cfg.light_wood_rough,cfg.light_paper_rough,cfg.light_rug_rough,cfg.light_card_normal) if enabled else Vector4.ONE)
	RenderingServer.global_shader_parameter_set("oasis_linen_detail",Vector2(cfg.light_card_distance,cfg.light_linen_tightness) if enabled else Vector2.ONE)
	RenderingServer.global_shader_parameter_set("oasis_polish",Vector3(cfg.light_card_gloss if enabled else 1.,float(mode == 6),cfg.get("light_preview_satin",1.) if enabled and mode == 0 else 1.))
	var ray := -sun.global_basis.z
	var slope := Vector2(ray.x,ray.z)/maxf(.25,-ray.y)
	RenderingServer.global_shader_parameter_set("oasis_sun_slope",slope)
	for mat in screen.tabletop.shadows.values():
		mat.set_shader_parameter("direction",slope)
	var contact := Vector4(1,1,1,0)
	transmission = Vector4.ZERO
	drift = 0.
	if enabled:
		contact = Vector4(contact_strength,cast,cfg.light_softness,1)
		drift = cfg.light_speed*.14 if cfg.light_motion else 0.
		transmission = Vector4(cfg.light_canopy,phase if drift>0 else 0.,cfg.light_rim,1)
	RenderingServer.global_shader_parameter_set("oasis_contact",contact)
	RenderingServer.global_shader_parameter_set("oasis_tent",transmission)

# The same orthogonal atlas covers the furthest visible tabletop in every
# phase. Only adjust its range when the camera's projection or tilt changes.
var camera_table
var last_lens := Vector3.ZERO

func _fit_shadows() -> void:
	if not is_instance_valid(camera_table): return
	var cam: Camera3D = camera_table.cam
	var lens := Vector3(cam.global_position.y,cam.global_basis.z.y,cam.fov)
	if last_lens.is_equal_approx(lens): return
	last_lens = lens
	var far_corner: Vector3 = camera_table._project(Vector2.ZERO,0.)
	var depth := (cam.global_position-far_corner).dot(cam.global_basis.z)
	key.directional_shadow_max_distance = maxf(2.,depth+2.)

func tick(delta: float) -> void:
	_fit_shadows()
	if cursor_radius > 0. and is_instance_valid(camera_table):
		var viewport: Viewport = camera_table.get_viewport()
		reflect_cursor(viewport.get_mouse_position(),viewport.get_visible_rect().size)
	if effects.pending: effects.try_capture()
	if drift <= 0.: return
	phase = fmod(phase+delta*drift,TAU*10.)
	transmission.y = phase
	RenderingServer.global_shader_parameter_set("oasis_tent",transmission)

func restore() -> void:
	camera_table = null
	cursor_radius = 0.
	reflect_cursor(Vector2.ZERO,Vector2.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_furl",Vector4(0.,1.,0.,0.))
	effects.restore()
	RenderingServer.global_shader_parameter_set("oasis_brass_env",Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_card_window",Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_paper_detail",Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_wood_detail",Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_rug_detail",Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_depth_tests",Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_card_direction",Vector3.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_linen_detail",Vector2.ONE)
	RenderingServer.global_shader_parameter_set("oasis_case_finish",Vector4.ONE)
	RenderingServer.global_shader_parameter_set("oasis_brass_window",Vector4(0,0,1,0))
	if is_instance_valid(key):
		for property in saved: key.set(property,saved[property])
	for lamp in [ceiling,bounce,cursor_metal,cursor_cards,cursor_hand]:
		if is_instance_valid(lamp): lamp.queue_free()
	RenderingServer.global_shader_parameter_set("oasis_wear",Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_finish",Vector4.ONE)
	RenderingServer.global_shader_parameter_set("oasis_polish",Vector3(1,0,1))
	drift = 0.
	RenderingServer.global_shader_parameter_set("oasis_sun_slope",Vector2.ZERO)
	RenderingServer.global_shader_parameter_set("oasis_contact",Vector4(1,1,1,0))
	RenderingServer.global_shader_parameter_set("oasis_tent",Vector4.ZERO)

