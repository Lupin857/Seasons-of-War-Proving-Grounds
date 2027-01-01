extends RefCounted

# The same clock removes wood and releases individual grains. The battle
# owns the clouds so a departing card cannot carry released sand away.
const GRAINS := preload("res://map/wound_particles.gdshader")
const WIND := Vector3(0.47,0.75,-0.94)
const Cloud = preload("res://map/battle_sand_cloud.gd")
var effect: ShaderMaterial
var clouds: Array[GPUParticles3D] = []
var started := false
var complete := false

func prepare(layer) -> void:
	effect = layer.wood.duplicate()
	for i in range(layer.count,layer.cubes.size()):
		layer.cubes[i].mesh.material_override = effect

func _release(layer, seconds: float) -> void:
	var tuning = layer.map_screen.hover_preview.tuning
	var linger: float = tuning.battle.cube_linger_ms * 0.001
	var settings: Dictionary = tuning.timings
	var cfg: Dictionary = tuning.battle
	var strength: float = settings.wind*cfg.cube_wind
	var count_scale: float = settings.density*cfg.cube_density
	for i in range(layer.count,layer.cubes.size()):
		var block: MeshInstance3D = layer.cubes[i].mesh
		var axis := block.global_basis.orthonormalized().transposed() * WIND.normalized()
		var phase := fmod((i-layer.count) * 0.618034,1.0)
		block.set_instance_shader_parameter("shed_axis",axis)
		block.set_instance_shader_parameter("shed_phase",phase)
		var contact: ShaderMaterial = layer.cubes[i].shadow.material_override
		contact.set_shader_parameter("shed_axis",axis)
		contact.set_shader_parameter("shed_phase",phase)
		# Only the low, newly released sand darkens the receiver. Its mean
		# travel is bounded by grain lifetime and the existing contact quad.
		var density := clampf(count_scale * 0.5,0.,1.) * smoothstep(0.,0.15,linger)*float(cfg.cube_opacity)
		var travel := minf(0.52,minf(linger,seconds)*strength)
		contact.set_shader_parameter("dust",Vector2(density,travel))
		if count_scale <= 0 or linger <= 0 or cfg.cube_opacity<=0: continue
		var cloud := Cloud.new()
		cloud.emitting = false
		# Keep the per-cube budget bounded, including on ultrawide displays.
		cloud.amount = clampi(roundi(layer.side * layer.side * count_scale * 0.4),1,1300)
		cloud.visibility_aabb = AABB(Vector3.ONE * -3.0,Vector3.ONE * 6.0)
		cloud.lifetime = maxf(seconds,layer.cubes[i].time) + linger + 0.12
		var ink := ShaderMaterial.new()
		ink.shader = GRAINS
		ink.set_shader_parameter("shed_axis",axis)
		ink.set_shader_parameter("shed_phase",phase)
		ink.set_shader_parameter("lifetime_max",linger)
		ink.set_shader_parameter("wind",strength)
		ink.set_shader_parameter("turbulence",settings.turbulence*cfg.cube_swirl)
		ink.set_shader_parameter("pitch",cfg.cube_grain_size*minf(.1,2.15/sqrt(float(cloud.amount))))
		ink.set_shader_parameter("spread",cfg.cube_spread)
		ink.set_shader_parameter("opacity",cfg.cube_opacity)
		ink.set_shader_parameter("color_time",cfg.cube_gold_ms*.001)
		ink.set_shader_parameter("red_tint",cfg.cube_red)
		ink.set_shader_parameter("fade_start",cfg.cube_fade)
		cloud.process_material = ink
		# markers sits on the fighter mesh. Its parent owns the entire battle.
		layer.markers.get_parent().get_parent().add_child(cloud)
		cloud.global_position = block.global_position
		cloud.configure(layer.map_screen,block.global_basis.x.length()*4.,Vector2(.45,-.89),Vector2(phase,1.-phase)*60.,cfg.cube_cursor)
		clouds.append(cloud)

func erode(layer, progress: float, seconds: float) -> void:
	if not started and progress > 0.0:
		started = true
		_release(layer,seconds)
	effect.set_shader_parameter("progress",progress)
	# Even with particle density at zero the solid still recedes.
	for i in range(layer.count,layer.cubes.size()):
		layer.cubes[i].shadow.material_override.set_shader_parameter("progress",progress)
	for i in clouds.size():
		var cloud := clouds[i]
		if not is_instance_valid(cloud): continue
		var block: MeshInstance3D = layer.cubes[layer.count+i].mesh
		var ink: ShaderMaterial = cloud.process_material
		ink.set_shader_parameter("source_pose",cloud.global_transform.affine_inverse() * block.global_transform)
		ink.set_shader_parameter("progress",progress)
		ink.set_shader_parameter("seconds",seconds)
	complete = progress >= 1.0

func cancel() -> void:
	if complete: return
	for cloud in clouds:
		if is_instance_valid(cloud): cloud.queue_free()
	clouds.clear()
