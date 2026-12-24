extends Node2D

# Emit along the trailing edges of the actual projected card. Grains move
# independently in screen space and finish drifting after the drag ends.
const Feel = preload("res://map/feel.gd")
const MAX_GRAINS := 180
var _rng := RandomNumberGenerator.new()
var _grains: Array[Dictionary] = []
var _previous := PackedVector2Array()
var _carry := 0.0
var _done := false
var _unit := 1.0
var _gust := Vector2.ZERO
var _turbulence := 0.0

func follow(screen, card: MeshInstance3D, breeze: Vector2) -> void:
	var quad: PackedVector2Array = screen.table._face_quad(card.global_transform)
	_unit = maxf(0.1,screen.get_viewport_rect().size.y / 900.0)
	var cfg: Dictionary = screen.hover_preview.tuning.timings
	_gust = breeze * 28.0 + Vector2(5.0,-32.0) * cfg.wind
	_turbulence = cfg.turbulence
	if not _previous.is_empty():
		var motion := (quad[0] + quad[2] - _previous[0] - _previous[2]) * 0.5
		_carry += motion.length() * Feel.values.density_fx / (2.2 * _unit)
		var count := mini(48, int(_carry))
		_carry -= floorf(_carry)
		for i in count:
			if _grains.size() >= MAX_GRAINS: break
			var j := _rng.randi_range(0, 1)
			# The opposite side of the quad trails when the picked edge leads.
			if (quad[j] - quad[j+2]).dot(motion) > 0.0: j += 2
			var k := (j + 1) % 4
			if (quad[k] - quad[(k+2)%4]).dot(motion) > 0.0: k = (j+3)%4
			var u := _rng.randf()
			var point := _previous[j].lerp(_previous[k],u).lerp(quad[j].lerp(quad[k],u),float(i)/count)
			_grains.append({"point":point, "age":0.0, "life":_rng.randf_range(0.3,0.75)*Feel.values.grain_life,
				"size":_rng.randf_range(0.45,1.0), "phase":_rng.randf_range(0.0,TAU)})
	_previous = quad

func finish() -> void:
	_done = true
	_previous.clear()

func _process(delta: float) -> void:
	for i in range(_grains.size()-1, -1, -1):
		var grain := _grains[i]
		grain.age += delta
		if grain.age >= grain.life:
			_grains.remove_at(i)
			continue
		var beat: float = grain.phase + grain.age * 8.0
		grain.point += (_gust + Vector2(sin(beat),cos(beat)) * _turbulence * 62.0) * delta * _unit * Feel.values.grain_speed
	queue_redraw()
	if _done and _grains.is_empty(): queue_free()

func _draw() -> void:
	for grain in _grains:
		if not _previous.is_empty() and Geometry2D.is_point_in_polygon(grain.point,_previous): continue
		var t: float = grain.age / grain.life
		var color := Color("#fff3b3").lerp(Color("#efab46"),t)
		color.a = 0.84 * (1.0 - t)
		draw_circle(grain.point, grain.size * _unit * Feel.values.grain_size, color, true, -1.0, true)
