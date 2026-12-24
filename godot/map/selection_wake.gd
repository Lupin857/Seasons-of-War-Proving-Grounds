extends GPUParticles2D

# Recycle particles throughout a long drag. Only the emission edge follows the
# card. Released grains continue through the same wind field as Mirage.
const Feel = preload("res://map/feel.gd")
var _ink := ShaderMaterial.new()
var _screen
var _previous := Vector2.INF
var _cursor := Vector2.INF
var _clock := 0.0
var _released := -1.0
var _unit := 1.0

func _init() -> void:
	emitting = false
	amount = 5400
	lifetime = 2.05
	fixed_fps = 0
	local_coords = true
	_ink.shader = preload("res://map/selection_wake.gdshader")
	process_material = _ink

func follow(screen, card: MeshInstance3D, _breeze: Vector2) -> void:
	var quad: PackedVector2Array = screen.table._face_quad(card.global_transform)
	var center := (quad[0] + quad[2]) * 0.5
	if not _screen:
		_screen = screen
		_previous = center
		_cursor = screen.pointer
		var wind = screen.hover_preview.view.wind
		_unit = maxf(0.1, screen.get_viewport_rect().size.y / 1080.0)
		visibility_rect = screen.get_viewport_rect().grow(300)
		material = wind.grain
		var spin := -1.0 if randf() < 0.5 else 1.0
		_ink.set_shader_parameter("swirl_a", wind._swirl(-1.0,spin))
		_ink.set_shader_parameter("swirl_b", wind._swirl(1.0,-spin))
		_ink.set_shader_parameter("flow_rate", randf_range(0.75,1.45))
		_ink.set_shader_parameter("flow_scale", randf_range(0.75,1.3))
		_ink.set_shader_parameter("gust_seed", Vector2(randf(),randf()) * 60.0)
		_ink.set_shader_parameter("erosion_axis", Vector2(randf_range(-0.35,0.35),-1))
		_ink.set_shader_parameter("held", true)
		_ink.set_shader_parameter("center",center)
		_ink.set_shader_parameter("face",Vector2(210,290)*_unit)
		emitting = true
	var travel := center - _previous
	_previous = center
	var j := 0
	for i in range(1,4):
		if quad[i].dot(travel) < quad[j].dot(travel): j = i
	_ink.set_shader_parameter("corner",quad[j])
	_ink.set_shader_parameter("edge_a",quad[(j+1)%4]-quad[j])
	_ink.set_shader_parameter("edge_b",quad[(j+3)%4]-quad[j])
	_ink.set_shader_parameter("travel",travel)
	var speed := travel.length() / maxf(0.001,get_process_delta_time() * _unit)
	_ink.set_shader_parameter("emission",clampf(speed / 1150.0,0.0,1.0) * Feel.values.density_fx / 3.0)

func finish() -> void:
	if _released >= 0.0: return
	_released = _clock
	_ink.set_shader_parameter("held",false)
	_ink.set_shader_parameter("emission",0.0)
	emitting = false

func _process(delta: float) -> void:
	if not is_instance_valid(_screen) or (_released >= 0.0 and _clock - _released > lifetime):
		queue_free()
		return
	_clock += delta
	var preview = _screen.hover_preview
	var cfg: Dictionary = preview.tuning.timings
	_ink.set_shader_parameter("clock",_clock)
	_ink.set_shader_parameter("turbulence",cfg.turbulence)
	_ink.set_shader_parameter("gust_speed",165.0 * _unit * cfg.wind)
	_ink.set_shader_parameter("radius",maxf(1.0,cfg.cursor_radius * _unit))
	_ink.set_shader_parameter("previous",_cursor)
	_cursor = _screen.pointer
	_ink.set_shader_parameter("cursor",_cursor)
	_ink.set_shader_parameter("breeze",preview.view.wind.velocity * cfg.cursor_force)
	_ink.set_shader_parameter("grain_size",maxf(1.0,2.1 * _unit * Feel.values.grain_size))
	_ink.set_shader_parameter("grain_life",Feel.values.grain_life)
	_ink.set_shader_parameter("grain_speed",Feel.values.grain_speed)
