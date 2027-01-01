extends RefCounted

# One impact per clock. Nothing here advances with frame delta or shader TIME.
const L = preload("res://map_lab/layout.gd")
const DUST = preload("res://map/attack_dust.gdshader")
const GRAIN = preload("res://map/attack_grain.gdshader")
const MAX_GRAINS := 700
const MAX_PAIRS := 21
const GRAIN_TIME := 0.56
const SKID_TIME := 0.36
const CARD := L.WORLD_CARD
var _pieces: Node3D
var _cam: Camera3D
var _settings: Dictionary
var _dust: MultiMeshInstance3D
var _grains: MultiMeshInstance3D
var _trails: Array[MultiMeshInstance3D] = [null,null]
var _shaking := false
var _rest_offset: Vector2
var _rest_fov: float
var _last_fov: float

func setup(pieces: Node3D, cam: Camera3D, settings: Dictionary) -> void:
	dispose()
	_pieces = pieces
	_cam = cam
	_settings = settings

func lifetime() -> float:
	return maxf(_settings.get("attack_grain_lifetime",GRAIN_TIME),maxf(_settings.get("attack_dust_lifetime",0.38),_settings.get("attack_shake_duration",0.18)))

func _batch(count: int, shader: Shader = DUST) -> MultiMeshInstance3D:
	var batch := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = shader != GRAIN
	var ink := ShaderMaterial.new()
	ink.shader = shader
	var puff := QuadMesh.new()
	puff.material = ink
	mm.mesh = puff
	mm.instance_count = count
	if shader == GRAIN:
		for i in count: mm.set_instance_transform(i,Transform3D.IDENTITY)
	batch.multimesh = mm
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pieces.add_child(batch)
	return batch

func impact(point: Vector3, age: float, strength: float, slam := false) -> void:
	if (slam and strength <= 0) or age < 0.0 or age >= lifetime() or not is_instance_valid(_pieces):
		_hide_impact()
		return
	var power := strength if slam else lerpf(0.48,1.0,clampf(strength,0.0,1.0))
	_camera(age,power * (0.28 if slam else 1.0))
	if slam: power *= 0.55
	_cloud(point,age,power,slam)
	_spray(point,age,power,slam)

func _cloud(point: Vector3, age: float, power: float, slam: bool) -> void:
	var t := age / maxf(0.05,_settings.get("attack_dust_lifetime",0.38))
	var count := clampi(roundi(_settings.get("attack_dust",1.0)*12.0),0,24)
	var opacity: float = _settings.get("attack_dust_opacity",0.38)
	if t >= 1.0 or count == 0 or opacity <= 0:
		if is_instance_valid(_dust): _dust.hide()
		return
	if not is_instance_valid(_dust): _dust = _batch(24)
	_dust.show()
	_dust.position = point
	var mm := _dust.multimesh
	mm.visible_instance_count = count
	var spread: float = (1.0-pow(1.0-t,3.0))*power*_settings.get("attack_dust_expansion",1.0)
	var size: float = (0.34+0.62*sqrt(t))*_settings.get("attack_dust_size",1.0)
	for i in count:
		var angle := i*2.399963
		var variation := fmod(i*0.413,1.0)
		var radius := 0.08 + (0.35+0.48*variation)*spread
		var pos := Vector3(cos(angle)*radius,0.045+t*0.16,sin(angle)*radius*(1.0 if slam else 0.45))
		if slam:
			pos.x += signf(cos(angle))*CARD.x*0.43
			pos.z += signf(sin(angle))*CARD.y*0.39
		var color := Color("eac38d").lerp(Color("b68149"),variation)
		color.a = opacity*power*(1.0-t)*(1.0-t)
		_puff(mm,i,pos,angle,Vector2(1.0,0.77)*size*(0.7+variation*0.56),color)

func _puff(mm: MultiMesh, i: int, pos: Vector3, angle: float, span: Vector2, color: Color) -> void:
	var basis := Basis(Vector3.UP,angle)*Basis(Vector3.RIGHT,-PI/2)*Basis.from_scale(Vector3(span.x,span.y,1.0))
	mm.set_instance_transform(i,Transform3D(basis,pos))
	mm.set_instance_color(i,color)

func _spray(point: Vector3, age: float, power: float, slam: bool) -> void:
	var count := clampi(roundi(350.0*power*_settings.get("attack_grains",1.0)),0,MAX_GRAINS)
	var life: float = _settings.get("attack_grain_lifetime",GRAIN_TIME)
	if age >= life or count == 0:
		if is_instance_valid(_grains): _grains.hide()
		return
	if not is_instance_valid(_grains):
		_grains = _batch(MAX_GRAINS,GRAIN)
		# The vertex shader displaces each face from its common origin.
		_grains.extra_cull_margin = 6.0
		var material := _grains.multimesh.mesh.surface_get_material(0) as ShaderMaterial
		material.render_priority = 1
		material.set_shader_parameter("card",CARD)
		material.set_shader_parameter("lifetime",life)
		material.set_shader_parameter("grain_size",_settings.get("attack_grain_size",1.0))
		material.set_shader_parameter("speed",_settings.get("attack_grain_speed",1.0))
		material.set_shader_parameter("gravity",_settings.get("attack_grain_gravity",12.0))
		material.set_shader_parameter("spread",_settings.get("attack_grain_spread",1.0))
		material.set_shader_parameter("wind",_settings.get("attack_grain_wind",1.0))
		material.set_shader_parameter("curl",_settings.get("attack_grain_curl",1.0))
	_grains.show()
	_grains.position = point
	_grains.multimesh.visible_instance_count = count
	var ink := _grains.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	ink.set_shader_parameter("age",age)
	ink.set_shader_parameter("power",power)
	ink.set_shader_parameter("slam",slam)

# Each trail starts at a trailing corner of the actual stack. A stepped
# stack exposes one outer corner on the last attachment and one on the unit.
func skid(point: Vector3, age: float, seat: int, strength: float, last_offset := Vector3.ZERO) -> void:
	var t := age/maxf(0.05,_settings.get("attack_skid_lifetime",SKID_TIME))
	var amount: float = _settings.get("attack_skid",1.0)
	var pairs := clampi(roundi(_settings.get("attack_skid_density",1.0)*7.0),0,MAX_PAIRS)
	if t < 0 or t >= 1 or amount <= 0 or pairs < 1 or not is_instance_valid(_pieces):
		if is_instance_valid(_trails[seat]): _trails[seat].hide()
		return
	if not is_instance_valid(_trails[seat]): _trails[seat] = _batch(MAX_PAIRS*2)
	var trail := _trails[seat]
	trail.show()
	trail.position = point
	var side := 1.0 if seat == 0 else -1.0
	var width: float = _settings.get("attack_skid_width",1.0)
	var reach: float = _settings.get("attack_skid_length",1.0)
	var mm := trail.multimesh
	mm.visible_instance_count = pairs*2
	for i in pairs*2:
		var edge := 1.0 if i%2 else -1.0
		var run := (floorf(i*0.5)+0.5)/pairs
		var variation := fmod(i*0.731+0.21,1.0)
		var corner := Vector3(edge*CARD.x*0.5,0,-side*CARD.y*0.5)
		if edge*last_offset.x > 0 or (is_zero_approx(last_offset.x) and side*last_offset.z < 0):
			corner += last_offset
		# Keep the haze just above the actual floor under the lowest sheet.
		var pos := corner
		pos.y = last_offset.y + 0.003
		pos.z += side*CARD.y*(run-1.0)*reach*0.22
		pos.x += edge*(0.012+t*0.065+0.023*variation)*width
		var color := Color("eac28a").lerp(Color("b47c43"),variation)
		color.a = amount*lerpf(0.26,0.42,strength)*(1.0-t)*smoothstep(0.0,0.11,t-run*0.32)
		var span := Vector2((0.10+t*0.14)*width,0.27*reach)*(0.82+0.42*variation)
		_puff(mm,i,pos,0.0,span,color)

func _camera(age: float, power: float) -> void:
	if not is_instance_valid(_cam): return
	var t := age/maxf(0.02,_settings.get("attack_shake_duration",0.18))
	var shake: float = _settings.get("attack_shake",1.0)
	var zoom: float = _settings.get("attack_zoom",0.0)*0.01
	if t >= 1.0 or (shake == 0 and zoom == 0):
		_restore_camera()
		return
	if not _shaking:
		_rest_offset = Vector2(_cam.h_offset,_cam.v_offset)
	# Keep a lens change made by BattleTransition during playback.
	if not _shaking or _cam.fov != _last_fov: _rest_fov = _cam.fov
	_shaking = true
	var envelope := power*(1.0-t)*exp(-t*float(_settings.get("attack_shake_decay",3.0)))
	var phase: float = TAU*age*_settings.get("attack_shake_frequency",17.0)
	_cam.h_offset = _rest_offset.x + 0.009*shake*envelope*sin(phase*0.78)
	_cam.v_offset = _rest_offset.y + 0.035*shake*envelope*cos(phase)
	_cam.fov = _rest_fov/(1.0+zoom*envelope)
	_last_fov = _cam.fov

func _restore_camera() -> void:
	if _shaking and is_instance_valid(_cam):
		_cam.h_offset = _rest_offset.x
		_cam.v_offset = _rest_offset.y
		if _cam.fov == _last_fov: _cam.fov = _rest_fov
	_shaking = false

func _hide_impact() -> void:
	_restore_camera()
	if is_instance_valid(_dust): _dust.hide()
	if is_instance_valid(_grains): _grains.hide()

func clear() -> void:
	_hide_impact()
	for trail in _trails:
		if is_instance_valid(trail): trail.hide()

func dispose() -> void:
	clear()
	for batch in [_dust,_grains,_trails[0],_trails[1]]:
		if is_instance_valid(batch): batch.queue_free()
	_dust = null
	_grains = null
	_trails = [null,null]
	_pieces = null
	_cam = null
