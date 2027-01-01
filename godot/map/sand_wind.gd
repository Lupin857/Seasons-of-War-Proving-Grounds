extends Node2D

# Screen-space sand lives behind the next preview, independent of its position.
signal airflow(start: Vector2, finish: Vector2, breeze: Vector2, radius: float)
signal flow_tick(start: Vector2, finish: Vector2, breeze: Vector2, radius: float, delta: float)
const LIMIT := 4
# At 5x, a standard unit uses ~95k grains and a battlefield ~194k.
# Protect the GPU against oversized custom previews without cutting a cloud short.
const MAX_GRAINS := 210000
var gusts: Array[GPUParticles2D] = []
var previous := Vector2.INF
var velocity := Vector2.ZERO
var rng := RandomNumberGenerator.new()
var grain := ShaderMaterial.new()

func _init() -> void:
	rng.randomize()
	grain.shader = preload("res://map/sand_dot.gdshader")

func track(point: Vector2, delta: float, settings: Dictionary) -> void:
	if previous == Vector2.INF: previous = point
	var unit := get_viewport_rect().size.y / 1080.0
	var motion := (point - previous) / maxf(delta, 0.001)
	velocity = velocity.lerp(motion.limit_length(1600.0 * unit), 1.0 - exp(-delta * 18.0))
	if point != previous and settings.cursor_force > 0:
		airflow.emit(previous,point,velocity*settings.cursor_force,maxf(1.0,settings.cursor_radius*unit))
	# Lingering 3D grains also need the decay after the pointer stops.
	flow_tick.emit(previous,point,velocity*settings.cursor_force,maxf(1.0,settings.cursor_radius*unit),delta)
	for cloud in gusts:
		var ink: ShaderMaterial = cloud.process_material
		var age: float = cloud.get_meta("age") + delta
		cloud.set_meta("age", age)
		ink.set_shader_parameter("clock", age)
		ink.set_shader_parameter("previous", previous)
		ink.set_shader_parameter("cursor", point)
		ink.set_shader_parameter("breeze", velocity * settings.cursor_force)
		ink.set_shader_parameter("radius", maxf(1.0, settings.cursor_radius * unit))
	previous = point

func clear(keep_match := -1) -> void:
	for cloud in gusts.duplicate():
		if keep_match != -1 and cloud.get_meta("order_match",-1) == keep_match: continue
		cloud.queue_free()
		gusts.erase(cloud)
	velocity = Vector2.ZERO
	previous = Vector2.INF

# Center, inverse radius and signed strength. Share each swirl across the
# cloud so nearby grains stay together instead of jittering independently.
func _swirl(side: float, spin: float) -> Vector4:
	return Vector4(side * rng.randf_range(0.08, 0.38), rng.randf_range(-0.33, 0.33),
		rng.randf_range(2.6, 6.4), spin * rng.randf_range(3.2, 7.8))

func flow_parameters() -> Dictionary:
	var spin := -1.0 if rng.randf() < 0.5 else 1.0
	return {
		"swirl_a":_swirl(-1.0, spin), "swirl_b":_swirl(1.0, -spin),
		"flow_rate":rng.randf_range(0.55, 1.65), "flow_scale":rng.randf_range(0.65, 1.5)
	}

func release(view) -> GPUParticles2D:
	return release_surface(view._stage.get_texture(), Rect2(view.position,view.size), view._effect,
		view.timings, view.exit_axis, view.OVERSCAN, view._amount)

# Use the same erosion field for a fading surface and the grains born on it.
# The source may be a partially exposed print or a transparent group of cubes.
func release_surface(source: Texture2D, area: Rect2, effect: ShaderMaterial,
		settings: Dictionary, axis: Vector2, overscan := 1.0, amount := 1.0,
		quad := PackedVector2Array()) -> GPUParticles2D:
	var face := area.size
	var unit := face.y / 367.0
	var seed := Vector2(rng.randf_range(0.0, 60.0), rng.randf_range(0.0, 60.0))
	var flick := (velocity * float(settings.cursor_force)).limit_length(900.0 * unit) / (900.0 * unit)
	# release_time increases along this axis, so the opposite edge goes first.
	if axis.is_zero_approx():
		axis = (flick + Vector2(rng.randf_range(-0.28, 0.28), -0.45)).normalized()
	if axis.is_zero_approx(): axis = Vector2.UP
	# The first column of grains lifts from the upwind edge.
	effect.set_shader_parameter("erosion_axis", axis)
	effect.set_shader_parameter("gust_seed", seed)
	if settings.density <= 0 or settings.linger <= 0: return null
	var pitch := maxf(1.6, 2.4 * unit) / sqrt(settings.density)
	var grid := (face * 1.08 / pitch).ceil()
	if grid.x * grid.y > MAX_GRAINS:
		pitch *= sqrt(grid.x * grid.y / MAX_GRAINS)
		grid = (face * 1.08 / pitch).floor().max(Vector2.ONE)
	var cloud := GPUParticles2D.new()
	cloud.emitting = false
	cloud.one_shot = true
	cloud.amount = int(grid.x * grid.y)
	cloud.explosiveness = 1.0
	cloud.fixed_fps = 0
	cloud.local_coords = true
	cloud.visibility_rect = get_viewport_rect().grow(300)
	cloud.lifetime = (settings.dismiss + settings.linger) / 1000.0 + 0.08
	cloud.material = grain
	cloud.set_meta("age", 0.0)
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://map/sand_grains.gdshader")
	var parameters := flow_parameters()
	parameters.merge({
		"source_print":source, "face":face, "center":area.get_center(),
		"grid":grid, "pitch":pitch, "overscan":overscan, "amount":amount,
		"erosion_axis":axis, "gust_seed":seed, "erosion":settings.dismiss / 1000.0,
		"lifetime_max":settings.linger / 1000.0, "color_time":settings.gold_time / 1000.0,
		"gust_speed":face.y * (0.38 + flick.length() * 0.65) * rng.randf_range(0.85,1.15) * settings.wind,
		"turbulence":settings.turbulence, "radius":1.0
	})
	if quad.size() == 4:
		parameters.projected = true
		parameters.top_edge = Vector4(quad[0].x,quad[0].y,quad[1].x,quad[1].y)
		parameters.bottom_edge = Vector4(quad[3].x,quad[3].y,quad[2].x,quad[2].y)
		parameters.center = (quad[0]+quad[1]+quad[2]+quad[3])*0.25
	for key in parameters: ink.set_shader_parameter(key, parameters[key])
	cloud.process_material = ink
	if gusts.size() >= LIMIT: gusts.pop_front().queue_free()
	gusts.append(cloud)
	add_child(cloud)
	cloud.finished.connect(func():
		gusts.erase(cloud)
		cloud.queue_free(), CONNECT_ONE_SHOT)
	cloud.emitting = true
	return cloud
